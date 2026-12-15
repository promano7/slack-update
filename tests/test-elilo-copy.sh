#!/bin/bash
#
# Tests of the copy to the EFI partition (D38 and D39) and of what the user reads
# about it, through the hidden test command --elilo-check of the root phase, whole
# runs of the root phase and the summary of the front end.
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

: "${SLACK_UPDATE:?SLACK_UPDATE must be the path of the built slack-update}"
: "${SLACK_UPDATE_ROOT_PHASE_BUILT:?SLACK_UPDATE_ROOT_PHASE_BUILT must be the built slack-update-root}"

GENERIC=kernel-generic-7.3.4-x86_64-1
TEST_PATH=${PATH}

# fresh - a new fixture that boots ELILO and follows kernel-generic 7.3.4.
fresh() {
	elilo_fixture_new
	PATH=${TEST_PATH}
	ESP="${R}/boot/efi"
	DIR="${ESP}/EFI/Slackware"
	CONF="${DIR}/elilo.conf"
	IMAGE="${DIR}/vmlinuz"
	INITRD="${DIR}/initrd.gz"
	KERNEL_NEW="${R}/boot/vmlinuz-7.3.7"
	INITRD_NEW="${R}/boot/initrd-7.3.7.img"
	PKGS="${R}/var/lib/pkgtools/packages"
	STATE="${R}/var/lib/slack-update/run-state"
	printf 'slackware64 kernel-generic 7.3.4 x86_64 1 %s ./slackware64/a txz\n' "${GENERIC}" \
		>"${R}/var/lib/slackpkg/pkglist"
	# A file of another system, and one of the user.
	esp_file EFI/Other/vmlinuz 'another system'
	esp_file EFI/Slackware/notes.txt 'mine'
}

# begin - what the beginning of a run keeps: the kernel records, and what ELILO
# follows.
begin() {
	run_root --kernel-records
	printf '%s\n' "${OUT}" >"${FIXTURE}/before"
	run_root --elilo-begin
}

# upgrade_kernel VER - replace kernel-generic 7.3.4, as upgradepkg and geninitrd
# do; what ELILO boots stays.
upgrade_kernel() {
	pkg_remove "${GENERIC}"
	rm -rf "${R:?}/lib/modules/7.3.4" "${R:?}/boot/vmlinuz-7.3.4" "${R:?}/boot/initrd-7.3.4.img"
	pkg_add "kernel-generic-$1-x86_64-1" "boot/vmlinuz-$1" "lib/modules/$1/"
	mkdir -p "${R}/lib/modules/$1"
	printf 'kernel %s\n' "$1" >"${R}/boot/vmlinuz-$1"
	printf 'initrd %s\n' "$1" >"${R}/boot/initrd-$1.img"
}

# owing - a fixture in which a run upgraded the kernel and the copy is due.
owing() {
	fresh
	[ -z "${1:-}" ] || eval "$1"
	begin
	upgrade_kernel 7.3.7
}

# state_get KEY - the value of KEY in run-state.
state_get() {
	sed -n "s/^$1=//p" "${STATE}"
}

# esp_list - every entry of the EFI partition, with the sum of each file.
esp_list() {
	(
		cd "${ESP}" || exit
		find . -type f -exec sha256sum {} + | LC_ALL=C sort -k 2
		find . ! -type f -printf '%y %p %l\n' | LC_ALL=C sort
	)
}

# left - the names that a copy leaves behind.
left() {
	find "${ESP}" -name '*.slack-update' -printf '%f\n'
}

# check ANSWER [all] - run the check with ANSWER on standard input. Sets VERDICT
# and BEFORE, the EFI partition before it.
check() {
	BEFORE=$(esp_list)
	printf '%s' "$1" >"${FIXTURE}/answer"
	run_root --elilo-check "${FIXTURE}/before" ${2:+"$2"} <"${FIXTURE}/answer"
	VERDICT=${OUT%%$'\n'*}
}

asked() {
	case "${ERR}" in
	*"Copy these files to the EFI partition now?"*) echo yes ;;
	*) echo no ;;
	esac
}

# unchanged NAME - the EFI partition is as it was before the check.
unchanged() {
	assert_equal "$1: the EFI partition is as it was" "${BEFORE}" "$(esp_list)"
}

# copied_only NAME FILE... - the EFI partition is as before but for FILEs, which
# are the kernel and the initrd of 7.3.7.
copied_only() {
	local name=$1 file expected=${BEFORE} sum
	shift
	for file in "$@"; do
		case "${file}" in
		*/vmlinuz* | */VMLINUZ) sum=$(sha256sum <"${KERNEL_NEW}") ;;
		*) sum=$(sha256sum <"${INITRD_NEW}") ;;
		esac
		expected=$(F=".${file#"${ESP}"}" S=${sum%% *} awk '
			{ if (substr($0, 67) == ENVIRON["F"]) print ENVIRON["S"] "  " ENVIRON["F"]; else print }' \
			<<<"${expected}")
	done
	assert_equal "${name}: these files, and no other" "${expected}" "$(esp_list)"
}

# fake COMMAND NTH PATTERN SCRIPT - put a COMMAND first in PATH that runs SCRIPT
# when an argument matches PATTERN for the NTH time, and then what the real one
# does.
fake() {
	local real
	real=$(PATH=${TEST_PATH} command -v "$1")
	mkdir -p "${FIXTURE}/bin"
	cat >"${FIXTURE}/bin/$1" <<END
#!/bin/bash
for arg; do
	case "\${arg}" in
	$3)
		echo x >>'${FIXTURE}/bin/$1.calls'
		if [ "\$(wc -l <'${FIXTURE}/bin/$1.calls')" -eq $2 ]; then
			$4
		fi
		break
		;;
	esac
done
exec ${real} "\$@"
END
	chmod 755 "${FIXTURE}/bin/$1"
	PATH=${FIXTURE}/bin:${TEST_PATH}
}

unfake() {
	PATH=${TEST_PATH}
	rm -rf "${FIXTURE:?}/bin"
}

POINT_KERNEL="@R@/boot/efi/EFI/Slackware/vmlinuz is not a copy of @R@/boot/vmlinuz-7.3.7"
POINT_INITRD="@R@/boot/efi/EFI/Slackware/initrd.gz is not a copy of @R@/boot/initrd-7.3.7.img"

# output_is NAME EXPECTED - the whole output, with @R@ for the fake root.
output_is() {
	assert_equal "$1" "${2//@R@/"${R}"}" "${OUT}"
}

# --- the question ---
owing
check ''
assert_equal "the question, word for word" \
	'The default entry of /boot/efi/EFI/Slackware/elilo.conf does not boot the installed kernel 7.3.7.
  /boot/vmlinuz-7.3.7     -> /boot/efi/EFI/Slackware/vmlinuz
  /boot/initrd-7.3.7.img  -> /boot/efi/EFI/Slackware/initrd.gz
Copy these files to the EFI partition now? [y/N] ' "${ERR//"${R}"/}"
output_is "end of input: declined" "declined
${POINT_KERNEL}
${POINT_INITRD}"
unchanged "end of input"
for answer in n N "" yes no Y? ' y' 1; do
	check "${answer}"$'\n'
	assert_equal "the answer '${answer}': declined" declined "${VERDICT}"
	unchanged "the answer '${answer}'"
done
printf 'kernel 7.3.7\n' >"${IMAGE}"
check $'n\n'
assert_equal "only the initrd differs: it is the only one listed" \
	'The default entry of /boot/efi/EFI/Slackware/elilo.conf does not boot the installed kernel 7.3.7.
  /boot/initrd-7.3.7.img  -> /boot/efi/EFI/Slackware/initrd.gz
Copy these files to the EFI partition now? [y/N] ' "${ERR//"${R}"/}"

# --- yes ---
OK_NEW="fixed
files copied to the EFI partition; ELILO boots the installed kernel 7.3.7, with its modules and initrd"
owing
check $'y\n'
assert_equal "yes: fixed" "${OK_NEW}" "${OUT}"
assert_equal "yes: the lines about the copy" \
	" [y/N] Copying /boot/vmlinuz-7.3.7 and /boot/initrd-7.3.7.img to the EFI partition ...
Checking what ELILO boots now ..." "$(printf '%s' "${ERR##*partition now?}" | sed "s|${R}||g")"
copied_only "yes" "${IMAGE}" "${INITRD}"
assert_equal "yes: the kernel" "kernel 7.3.7" "$(cat "${IMAGE}")"
assert_equal "yes: the initrd" "initrd 7.3.7" "$(cat "${INITRD}")"
assert_equal "yes: nothing is left" "" "$(left)"
check '' all
assert_equal "yes: the next check asks nothing" "ok no" "${VERDICT} $(asked)"
owing
check $'Y\n'
assert_equal "Y: fixed" "${OK_NEW}" "${OUT}"
owing
printf 'kernel 7.3.7\n' >"${IMAGE}"
check $'y\n'
assert_equal "only the initrd: fixed" "${OK_NEW}" "${OUT}"
copied_only "only the initrd" "${INITRD}"
owing
printf 'initrd 7.3.7\n' >"${INITRD}"
check $'y\n'
assert_equal "only the kernel: fixed" "${OK_NEW}" "${OUT}"
copied_only "only the kernel" "${IMAGE}"

# The names on the EFI partition are in upper case.
owing 'mv "${IMAGE}" "${DIR}/VMLINUZ"; mv "${INITRD}" "${DIR}/INITRD.GZ"'
check $'y\n'
assert_equal "names in upper case: fixed" "${OK_NEW}" "${OUT}"
assert_contains "names in upper case: the real names" " -> ${DIR}/VMLINUZ"$'\n' "${ERR}"
copied_only "names in upper case" "${DIR}/VMLINUZ" "${DIR}/INITRD.GZ"
assert_equal "names in upper case: the initrd" "initrd 7.3.7" "$(cat "${DIR}/INITRD.GZ")"

# Without an initrd, only the kernel.
owing "sed -i '/initrd/d' \"\${CONF}\""
check $'y\n'
assert_equal "no initrd in elilo.conf: fixed" \
	"fixed
files copied to the EFI partition; ELILO boots the installed kernel 7.3.7, with its modules" "${OUT}"
copied_only "no initrd in elilo.conf" "${IMAGE}"

# Another image with the same pair.
owing "printf 'image=vmlinuz\n\tlabel=two\n\tinitrd=initrd.gz\n' >>\"\${CONF}\""
check $'y\n'
assert_equal "another image with the same pair: fixed" "${OK_NEW}" "${OUT}"
owing "printf 'image=other\n\tlabel=two\n\tinitrd=other.gz\n' >>\"\${CONF}\""
check $'y\n'
assert_equal "another image with other files: fixed" "${OK_NEW}" "${OUT}"

# A version in the name of the ELILO directory is no matter.
owing 'mv "${DIR}" "${ESP}/EFI/Slackware-15.0"; DIR="${ESP}/EFI/Slackware-15.0"
	CONF="${DIR}/elilo.conf" IMAGE="${DIR}/vmlinuz" INITRD="${DIR}/initrd.gz"
	efi_entry 0004 1 "${EFI_GUID}" "\\EFI\\Slackware-15.0\\elilo.efi"
	sed -i "s/Slackware/Slackware-15.0/" "${R}/proc/cmdline"'
check $'y\n'
assert_equal "a version in the directory: fixed" "${OK_NEW}" "${OUT}"

# --- not offered ---

# refused NAME RE_WHY [ANSWER] - failed with the two points and RE_WHY, nothing
# asked and nothing changed, also with a yes.
refused() {
	check $'y\n'
	output_is "$1: not offered" "failed
${POINT_KERNEL}
${POINT_INITRD}
$2"
	assert_equal "$1: not asked" no "$(asked)"
	unchanged "$1"
}
NO_COPY="slack-update does not copy the files:"
owing
esp_mount ro,relatime
refused "mounted read-only" "${NO_COPY} /boot/efi is mounted read-only"
esp_mount rw,relatime vfat /dev/sda1 ro
refused "a read-only file system" "${NO_COPY} /boot/efi is mounted read-only"
owing
rm "${IMAGE:?}"
ln -s ../Other/vmlinuz "${IMAGE}"
refused "a symbolic link as the kernel" "${NO_COPY} vmlinuz is not a file of the EFI partition"
assert_equal "a symbolic link as the kernel: its target" "another system" "$(cat "${ESP}/EFI/Other/vmlinuz")"
owing
rm "${INITRD:?}"
mkdir "${INITRD}"
refused "a directory as the initrd" "${NO_COPY} initrd.gz is not a file of the EFI partition"
# A file that is not there is not a link or a directory: neither point nor advice
# says so.
NOT_THERE="is not there yet: slack-update only replaces files that are there"
owing
rm "${IMAGE:?}"
check $'y\n'
output_is "no kernel on the EFI partition: not offered" "failed
@R@/boot/efi/EFI/Slackware/vmlinuz is not there yet: it must be a copy of @R@/boot/vmlinuz-7.3.7
${POINT_INITRD}
${NO_COPY} vmlinuz ${NOT_THERE}"
assert_equal "no kernel on the EFI partition: not asked" no "$(asked)"
unchanged "no kernel on the EFI partition"
NOT_THERE_OUT=${OUT} NOT_THERE_R=${R}
owing
rm "${IMAGE:?}"
ln -s nowhere "${IMAGE}"
refused "a link that leads nowhere as the kernel" "${NO_COPY} vmlinuz is not a file of the EFI partition"
owing
printf 'mine\n' >"${IMAGE}"
refused "a kernel that changed" "${NO_COPY} @R@/boot/efi/EFI/Slackware/vmlinuz changed since the beginning of this run"
owing
printf 'mine\n' >"${INITRD}"
refused "an initrd that changed" "${NO_COPY} @R@/boot/efi/EFI/Slackware/initrd.gz changed since the beginning of this run"
owing
printf 'format=1\nstate=in-progress\nbootloader=elilo-efi\nelilo_package=kernel-generic\nelilo_files=/EFI/Slackware/vmlinuz:/EFI/Slackware/initrd.gz\n' >"${STATE}"
refused "no sums in run-state" "${NO_COPY} @R@/boot/efi/EFI/Slackware/vmlinuz changed since the beginning of this run"
owing "printf 'image=vmlinuz\n\tlabel=two\n\tinitrd=other.gz\n' >>\"\${CONF}\""
refused "another image with another initrd" \
	"${NO_COPY} another entry of elilo.conf has one of its files with another one"
owing "printf 'image=vmlinuz.slack-update\n\tlabel=two\n' >>\"\${CONF}\"; esp_file EFI/Slackware/vmlinuz.slack-update mine"
refused "an image with the name of a copy" \
	"${NO_COPY} an entry of elilo.conf names @R@/boot/efi/EFI/Slackware/vmlinuz.slack-update"
# The same with an elilo-x86_64.conf alone (fact 220): the points name it.
X86_64="mv \"\${CONF}\" \"\${DIR}/elilo-x86_64.conf\"; CONF=\"\${DIR}/elilo-x86_64.conf\""
owing "printf 'image=vmlinuz\n\tlabel=two\n\tinitrd=other.gz\n' >>\"\${CONF}\"; ${X86_64}"
refused "elilo-x86_64.conf alone, another image with another initrd" \
	"${NO_COPY} another entry of elilo-x86_64.conf has one of its files with another one"
owing "printf 'image=vmlinuz.slack-update\n\tlabel=two\n' >>\"\${CONF}\"; esp_file EFI/Slackware/vmlinuz.slack-update mine; ${X86_64}"
refused "elilo-x86_64.conf alone, an image with the name of a copy" \
	"${NO_COPY} an entry of elilo-x86_64.conf names @R@/boot/efi/EFI/Slackware/vmlinuz.slack-update"
# The same beside a file that is already the new one: a file that elilo.conf names
# is never removed as a leftover, whatever comes later.
for space in 1024 36700160; do
	owing "printf 'image=vmlinuz.slack-update\n\tlabel=two\n' >>\"\${CONF}\"; esp_file EFI/Slackware/vmlinuz.slack-update mine"
	printf 'kernel 7.3.7\n' >"${IMAGE}"
	export FAKE_DF_FREE=${space}
	check $'y\n'
	output_is "the kernel is new, an image has the name of its copy, ${space} KiB" "failed
${POINT_INITRD}
${NO_COPY} an entry of elilo.conf names @R@/boot/efi/EFI/Slackware/vmlinuz.slack-update"
	unchanged "the kernel is new, an image has the name of its copy, ${space} KiB"
	owing 'sed -i "s/=initrd\.gz/=vmlinuz.slack-update/" "${CONF}"; mv "${INITRD}" "${IMAGE}.slack-update"'
	printf 'kernel 7.3.7\n' >"${IMAGE}"
	export FAKE_DF_FREE=${space}
	check $'y\n'
	output_is "the kernel is new, the initrd has the name of its copy, ${space} KiB" "failed
@R@/boot/efi/EFI/Slackware/vmlinuz.slack-update is not a copy of @R@/boot/initrd-7.3.7.img
${NO_COPY} an entry of elilo.conf names @R@/boot/efi/EFI/Slackware/vmlinuz.slack-update"
	unchanged "the kernel is new, the initrd has the name of its copy, ${space} KiB"
	owing "printf 'image=vmlinuz\n\tlabel=two\n\tinitrd=initrd.gz\nimage=other\n\tlabel=three\n\tinitrd=INITRD.GZ.slack-update\n' >>\"\${CONF}\"; esp_file EFI/Slackware/initrd.gz.slack-update mine"
	printf 'initrd 7.3.7\n' >"${INITRD}"
	export FAKE_DF_FREE=${space}
	check $'y\n'
	output_is "the initrd is new, another initrd has the name of its copy, ${space} KiB" "failed
${POINT_KERNEL}
${NO_COPY} an entry of elilo.conf names @R@/boot/efi/EFI/Slackware/initrd.gz.slack-update"
	unchanged "the initrd is new, another initrd has the name of its copy, ${space} KiB"
done
# As vfat does with a short name: another name of the same file.
owing "printf 'image=VMLINU~1.SLA\n\tlabel=two\n' >>\"\${CONF}\"; esp_file EFI/Slackware/vmlinuz.slack-update mine; ln \"\${IMAGE}.slack-update\" \"\${DIR}/VMLINU~1.SLA\""
refused "another name of the file with the name of a copy" \
	"${NO_COPY} an entry of elilo.conf names @R@/boot/efi/EFI/Slackware/vmlinuz.slack-update"
owing
printf 'kernel 7.3.7\n' >"${IMAGE}"
mkdir "${IMAGE}.slack-update"
check $'y\n'
output_is "a directory with the name of the copy of the other file" "failed
${POINT_INITRD}
${NO_COPY} @R@/boot/efi/EFI/Slackware/vmlinuz.slack-update is in the way"
unchanged "a directory with the name of the copy of the other file"
owing
mkdir "${IMAGE}.slack-update"
refused "a directory with the name of a copy" \
	"${NO_COPY} @R@/boot/efi/EFI/Slackware/vmlinuz.slack-update is in the way"
owing
mkfifo "${INITRD}.slack-update"
refused "a pipe with the name of a copy" \
	"${NO_COPY} @R@/boot/efi/EFI/Slackware/initrd.gz.slack-update is in the way"
if [ "${EUID}" -ne 0 ]; then
	owing
	chmod 000 "${INITRD_NEW}"
	refused "an initrd that cannot be read" "${NO_COPY} @R@/boot/initrd-7.3.7.img cannot be read"
	chmod 644 "${INITRD_NEW}"
else
	printf '# skipped: root reads every file\n'
fi
owing
: >"${KERNEL_NEW}"
check $'y\n'
output_is "an empty kernel" "failed
@R@/boot/vmlinuz-7.3.7 is empty or not a regular file (version 7.3.7)
${POINT_INITRD}"
unchanged "an empty kernel"

# versioned - a fixture whose elilo.conf has versions in the names of the files.
versioned() {
	owing 'sed -i -e "s/=vmlinuz$/=vmlinuz-7.3.4/" -e "s/=initrd\.gz/=initrd-7.3.4.img/" "${CONF}"
		mv "${IMAGE}" "${DIR}/vmlinuz-7.3.4"; mv "${INITRD}" "${DIR}/initrd-7.3.4.img"
		sed -i "s/vmlinuz/vmlinuz-7.3.4/" "${R}/proc/cmdline"'
}
VERSION_POINTS="@R@/boot/efi/EFI/Slackware/vmlinuz-7.3.4 is not a copy of @R@/boot/vmlinuz-7.3.7
@R@/boot/efi/EFI/Slackware/initrd-7.3.4.img is not a copy of @R@/boot/initrd-7.3.7.img
${NO_COPY} vmlinuz-7.3.4 has a version in its name, so @R@/boot/efi/EFI/Slackware/elilo.conf must name the new ones"
versioned
check $'y\n'
output_is "a version in the names" "failed
${VERSION_POINTS}"
unchanged "a version in the names"
versioned
rm "${R:?}/boot/initrd-7.3.7.img"
check $'y\n'
output_is "a version in the names, and no initrd" "failed
@R@/boot/efi/EFI/Slackware/vmlinuz-7.3.4 is not a copy of @R@/boot/vmlinuz-7.3.7
@R@/boot/initrd-7.3.7.img does not exist (version 7.3.7)
${NO_COPY} vmlinuz-7.3.4 has a version in its name, so @R@/boot/efi/EFI/Slackware/elilo.conf must name the new ones"

# --- free space ---
owing
export FAKE_DF_FREE=1024
check $'y\n'
output_is "not enough space" "failed
${POINT_KERNEL}
${POINT_INITRD}
no file was replaced: 1025 KiB are needed on /boot/efi and 1024 KiB are free"
unchanged "not enough space"
export FAKE_DF_FREE=1025
check $'y\n'
assert_equal "just enough space" "${OK_NEW}" "${OUT}"
owing
truncate -s 5000000 "${KERNEL_NEW}"
truncate -s 1000000 "${INITRD_NEW}"
export FAKE_DF_FREE=6883
check $'y\n'
assert_contains "the size of both files" "6884 KiB are needed on /boot/efi and 6883 KiB are free" "${OUT}"
export FAKE_DF_FREE=6884
check $'y\n'
assert_equal "both fit" fixed "${VERDICT}"
owing
truncate -s 5000000 "${KERNEL_NEW}"
cp "${KERNEL_NEW}" "${IMAGE}"
export FAKE_DF_FREE=1025
check $'y\n'
assert_equal "only what is copied counts" fixed "${VERDICT}"
owing
export FAKE_DF_FREE=much
check $'y\n'
output_is "the free space is not known" "failed
${POINT_KERNEL}
${POINT_INITRD}
no file was replaced: the free space on /boot/efi is not known"
unchanged "the free space is not known"

# --- leftovers ---
owing
printf 'half a ker' >"${IMAGE}.slack-update"
check ''
assert_equal "a leftover stays until a yes" "half a ker" "$(cat "${IMAGE}.slack-update")"
check $'y\n'
assert_equal "a leftover: fixed" "${OK_NEW}" "${OUT}"
assert_equal "a leftover: nothing is left" "" "$(left)"
assert_equal "a leftover: the kernel" "kernel 7.3.7" "$(cat "${IMAGE}")"
owing
for target in ../Other/vmlinuz nothing.txt; do
	owing
	ln -s "${target}" "${IMAGE}.slack-update"
	check $'y\n'
	assert_equal "a link ${target} as a leftover: fixed" "${OK_NEW}" "${OUT}"
	assert_equal "a link ${target} as a leftover: what it names is not written" \
		"another system no" \
		"$(cat "${ESP}/EFI/Other/vmlinuz") $([ -e "${DIR}/nothing.txt" ] && echo yes || echo no)"
	assert_equal "a link ${target} as a leftover: the kernel is a file" "regular file" \
		"$(LC_ALL=C stat -c %F "${IMAGE}")"
done
# A link that comes after the leftovers were removed.
owing
fake cp 1 '*.slack-update' "ln -s ../Other/vmlinuz '${INITRD}.slack-update'"
check $'y\n'
assert_equal "a link put in the way of cp is not written through" "another system" \
	"$(cat "${ESP}/EFI/Other/vmlinuz")"
# The leftover of the file that does not differ, and other names.
owing
printf 'kernel 7.3.7\n' >"${IMAGE}"
printf 'x' >"${IMAGE}.slack-update"
printf 'x' >"${DIR}/notes.txt.slack-update"
check $'y\n'
assert_equal "the leftover of the other file goes, a file of the user stays" \
	"fixed notes.txt.slack-update" "${VERDICT} $(left)"

# --- failures of the commands ---

# fails NAME COMMAND NTH PATTERN SCRIPT TEXT - the command fails: nothing is
# changed, nothing is left, and TEXT is the last line; then it works.
fails() {
	owing
	fake "$2" "$3" "$4" "$5"
	check $'y\n'
	assert_equal "$1: failed" failed "${VERDICT}"
	output_is "$1: the output" "failed
${POINT_KERNEL}
${POINT_INITRD}
$6"
	unchanged "$1"
	unfake
	check $'y\n' all
	assert_equal "$1: the next time" "${OK_NEW}" "${OUT}"
}
COPY_KERNEL="no file was replaced: the copy of @R@/boot/vmlinuz-7.3.7 to @R@/boot/efi/EFI/Slackware/vmlinuz.slack-update failed"
COPY_INITRD="no file was replaced: the copy of @R@/boot/initrd-7.3.7.img to @R@/boot/efi/EFI/Slackware/initrd.gz.slack-update failed"
fails "cp of the first" cp 1 '*.slack-update' 'exit 1' "${COPY_INITRD}"
fails "cp of the second" cp 2 '*.slack-update' 'exit 1' "${COPY_KERNEL}"
fails "cp of the second, half way" cp 2 '*.slack-update' 'printf half >"${!#}"; exit 1' "${COPY_KERNEL}"
fails "cmp of the first" cmp 1 '*.slack-update' 'exit 1' "${COPY_INITRD}"
fails "cmp of the second" cmp 2 '*.slack-update' 'exit 2' "${COPY_KERNEL}"
fails "a copy that differs" cmp 2 '*.slack-update' 'printf x >>"${!#}"' "${COPY_KERNEL}"
fails "sync of the first" sync 1 '*.slack-update' 'exit 1' "${COPY_INITRD}"
fails "sync of the second" sync 2 '*.slack-update' 'exit 1' "${COPY_KERNEL}"
fails "the first mv" mv 1 '*.slack-update' 'exit 1' "no file was replaced: mv failed"
# The copy of the first cannot be removed after the second failed.
owing
fake rm 1 '*.slack-update' 'exit 1'
fake cp 2 '*.slack-update' 'exit 1'
check $'y\n'
assert_equal "a copy that cannot be removed is named" \
	"${COPY_KERNEL//@R@/"${R}"} (${INITRD}.slack-update could not be removed)" "${OUT##*$'\n'}"
unfake
check $'y\n'
assert_equal "a copy that could not be removed: the next time" "${OK_NEW}" "${OUT}"
assert_equal "a copy that could not be removed: nothing is left then" "" "$(left)"
owing
printf 'x' >"${IMAGE}.slack-update"
fake rm 1 '*.slack-update' 'exit 1'
check $'y\n'
assert_equal "a leftover that cannot be removed" \
	"no file was replaced: ${IMAGE}.slack-update could not be removed" "${OUT##*$'\n'}"
unchanged "a leftover that cannot be removed"
owing
fake stat 1 '*initrd-7.3.7.img' 'exit 1'
check $'y\n'
assert_equal "no size" "no file was replaced: the size of ${INITRD_NEW} is not known" "${OUT##*$'\n'}"
unchanged "no size"

# The second mv: the one state in between that there can be.
owing
fake mv 2 '*.slack-update' 'exit 1'
check $'y\n'
output_is "the second mv: failed, and the truth" "failed
${POINT_KERNEL}
mv failed: @R@/boot/efi/EFI/Slackware/initrd.gz is the new one and @R@/boot/efi/EFI/Slackware/vmlinuz is still the old one"
copied_only "the second mv" "${INITRD}"
assert_equal "the second mv: nothing is left" "" "$(left)"
# The sync at the end.
owing
fake sync 1 '-f' 'exit 1'
check $'y\n'
assert_equal "the last sync" \
	"failed
the files were replaced, but sync -f ${ESP} failed: run sync before the machine is restarted" "${OUT}"
copied_only "the last sync" "${IMAGE}" "${INITRD}"
unfake
check '' all
assert_equal "the last sync: the next time" ok "${VERDICT}"

# The order: both are copied, flushed and compared, then the initrd is renamed
# before the kernel.
owing
for name in cp sync cmp mv; do
	fake "${name}" 0 '*.slack-update' :
	sed -i "s|^\t\techo x.*|\t\tprintf '%s %s\\\\n' ${name} \"\${!###*/}\" >>'${FIXTURE}/order'|" \
		"${FIXTURE}/bin/${name}"
done
check $'y\n'
assert_equal "the order" "cp initrd.gz.slack-update
sync initrd.gz.slack-update
cmp initrd.gz.slack-update
cp vmlinuz.slack-update
sync vmlinuz.slack-update
cmp vmlinuz.slack-update
mv initrd.gz
mv vmlinuz" "$(cat "${FIXTURE}/order")"

# --- what changes while the question is open, and while the files are copied ---

# meanwhile NAME SCRIPT - SCRIPT runs between the question and its answer.
meanwhile() {
	owing
	BEFORE=$(esp_list)
	mkfifo "${FIXTURE}/in"
	"${SLACK_UPDATE_ROOT_PHASE_BUILT}" --elilo-check "${FIXTURE}/before" \
		<"${FIXTURE}/in" >"${FIXTURE}/out" 2>"${FIXTURE}/err" &
	BG=$!
	exec 5>"${FIXTURE}/in"
	wait_for_text "${FIXTURE}/err" 'now? [y/N]' || fail "$1: the question" "not asked"
	eval "$2"
	(printf 'y\n' >&5)
	exec 5>&-
	wait "${BG}"
	OUT=$(cat "${FIXTURE}/out")
	VERDICT=${OUT%%$'\n'*}
}

# wait_for_text FILE TEXT - wait up to ten seconds until FILE has TEXT.
wait_for_text() {
	local i
	for i in $(seq 1 100); do
		if grep -q -F -e "$2" "$1" 2>/dev/null; then
			return 0
		fi
		sleep 0.1
	done
	return 1
}
CHANGED="nothing was copied: what is to be copied changed while the question was open"
meanwhile "a file changed" 'printf "mine\n" >"${IMAGE}"'
assert_equal "a file changed at the question: failed" \
	"failed ${NO_COPY} ${IMAGE} changed since the beginning of this run" "${VERDICT} ${OUT##*$'\n'}"
assert_equal "a file changed at the question: it stays" "mine initrd 7.3.4" \
	"$(cat "${IMAGE}") $(cat "${INITRD}")"
meanwhile "unmounted" "sed -i '/efi/d' \"\${R}/proc/self/mountinfo\""
assert_equal "unmounted at the question: failed" failed "${VERDICT}"
unchanged "unmounted at the question"
meanwhile "another elilo.conf" 'sed -i "s/initrd\.gz/initrd.new/" "${CONF}"; esp_file EFI/Slackware/initrd.new x'
assert_equal "elilo.conf changed at the question: failed" failed "${VERDICT}"
assert_equal "elilo.conf changed at the question: nothing copied" "kernel 7.3.4 initrd 7.3.4 x" \
	"$(cat "${IMAGE}") $(cat "${INITRD}") $(cat "${DIR}/initrd.new")"
meanwhile "one was copied" 'cp "${INITRD_NEW}" "${INITRD}"'
assert_equal "a copy by hand of one at the question: failed" "failed ${CHANGED}" "${VERDICT} ${OUT##*$'\n'}"
assert_equal "a copy by hand of one at the question: the kernel" "kernel 7.3.4" "$(cat "${IMAGE}")"
meanwhile "both were copied" 'cp "${INITRD_NEW}" "${INITRD}"; cp "${KERNEL_NEW}" "${IMAGE}"'
assert_equal "a copy by hand of both at the question: ok, and no word of a copy" \
	"ok
ELILO boots the installed kernel 7.3.7, with its modules and initrd" "${OUT}"
meanwhile "an entry names the copy" 'printf "image=vmlinuz.slack-update\n\tlabel=two\n" >>"${CONF}"; esp_file EFI/Slackware/vmlinuz.slack-update mine'
assert_equal "an entry that names the copy at the question: failed" \
	"failed ${NO_COPY} an entry of elilo.conf names ${IMAGE}.slack-update" "${VERDICT} ${OUT##*$'\n'}"
assert_equal "an entry that names the copy at the question: its file" mine "$(cat "${IMAGE}.slack-update")"
# Between the copies and the renames.
owing
fake cmp 2 '*.slack-update' "printf 'mine\n' >'${IMAGE}'"
check $'y\n'
assert_equal "a file that changes before the renames: failed" \
	"failed no file was replaced: ${IMAGE} changed meanwhile" "${VERDICT} ${OUT##*$'\n'}"
assert_equal "a file that changes before the renames: it stays" "mine initrd 7.3.4 " \
	"$(cat "${IMAGE}") $(cat "${INITRD}") $(left)"
owing
fake cmp 2 '*.slack-update' "sed -i '/efi/d' '${R}/proc/self/mountinfo'"
check $'y\n'
assert_equal "unmounted before the renames: failed" failed "${VERDICT}"
unchanged "unmounted before the renames"
# The copies cannot be removed there, and that is said.
LEFT="may be left on the EFI partition: the next copy removes it)"
owing
fake cmp 2 '*.slack-update' "sed -i '/efi/d' '${R}/proc/self/mountinfo'; /usr/bin/cmp \"\$@\"; mv '${ESP}' '${FIXTURE}/away'; mkdir '${ESP}'; exit 0"
check $'y\n'
assert_equal "really unmounted before the renames" \
	"failed ${NO_COPY} it is not known whether /boot/efi can be written (${INITRD}.slack-update ${LEFT} (${IMAGE}.slack-update ${LEFT}" \
	"${VERDICT} ${OUT##*$'\n'}"
owing
fake cp 2 '*.slack-update' "mv '${ESP}' '${FIXTURE}/away'; mkdir '${ESP}'"
check $'y\n'
assert_equal "unmounted before the second copy" \
	"${COPY_KERNEL//@R@/"${R}"} (${INITRD}.slack-update ${LEFT}" "${OUT##*$'\n'}"
# What appears with the name of a copy is not one, and stays.
owing
fake cp 1 '*.slack-update' "printf 'mine\n' >'${IMAGE}.slack-update'"
check $'y\n'
assert_equal "a file that takes the name of a copy: failed" \
	"failed ${COPY_KERNEL//@R@/"${R}"}" "${VERDICT} ${OUT##*$'\n'}"
assert_equal "a file that takes the name of a copy: it stays" "mine vmlinuz.slack-update" \
	"$(cat "${IMAGE}.slack-update") $(left)"

# --- quoting: names that are not plain ---

# odd_names DIRECTORY - a fixture whose ELILO directory has that name, and whose
# run-state follows it.
odd_names() {
	fresh
	mv "${DIR}" "${ESP}/EFI/$1"
	DIR="${ESP}/EFI/$1"
	CONF="${DIR}/elilo.conf" IMAGE="${DIR}/vmlinuz" INITRD="${DIR}/initrd.gz"
	efi_entry 0004 1 "${EFI_GUID}" "\\EFI\\$1\\elilo.efi"
	run_root --kernel-records
	printf '%s\n' "${OUT}" >"${FIXTURE}/before"
	printf 'format=1\nstate=in-progress\nbootloader=elilo-efi\nelilo_package=kernel-generic\nelilo_sums=%s:%s\nelilo_files=%s:%s\n' \
		"$(sha256sum <"${IMAGE}" | cut -d ' ' -f 1)" "$(sha256sum <"${INITRD}" | cut -d ' ' -f 1)" \
		"/EFI/$1/vmlinuz" "/EFI/$1/initrd.gz" >"${STATE}"
	upgrade_kernel 7.3.7
}
for name in "a; b" "it's \$(touch x)" 'x is not a copy of y' 'a&b|c*'; do
	odd_names "${name}"
	check ''
	assert_equal "directory '${name}': declined" declined "${VERDICT}"
	assert_contains "directory '${name}': shown as it is" " -> ${IMAGE}"$'\n' "${ERR}"
	printf -v quoted '%q' "${IMAGE}"
	assert_equal "directory '${name}': quoted in the point" \
		"${quoted} is not a copy of ${KERNEL_NEW}" "$(sed -n 2p <<<"${OUT}")"
	assert_equal "directory '${name}': no separator of points" 0 "$(grep -c '; ' <<<"${OUT}")"
	check $'y\n'
	assert_equal "directory '${name}': fixed" "${OK_NEW}" "${OUT}"
	assert_equal "directory '${name}': the kernel" "kernel 7.3.7" "$(cat "${IMAGE}")"
done

# advice_lines RESULT - the advice for the points of OUT.
advice_lines() {
	local -a points
	mapfile -t points <<<"${OUT#*$'\n'}"
	(
		# shellcheck source=src/elilo-common.sh
		. "${tests_dir}/../src/elilo-common.sh"
		# shellcheck disable=SC2034 # read by elilo_advice
		RS_ELILO_PACKAGE=kernel-generic RS_ELILO_FILES="${FILES:-}" CY_BOOT="${R}/boot" CY_PKG_DB="${PKGS}"
		advice_block "" "" elilo_advice "${VERDICT}" "${points[@]}"
	)
}

# odd_advice NAME SCRIPT TEXT... - with a directory that has blanks, after SCRIPT,
# the advice has each TEXT, where @D@ is the directory, quoted.
odd_advice() {
	local name=$1 script=$2 quoted text
	shift 2
	for dir in "My Slackware" "My  line 3 (x) boots is" "a changed since b"; do
		odd_names "${dir}"
		FILES="/EFI/${dir}/vmlinuz:/EFI/${dir}/initrd.gz"
		eval "${script}"
		check ''
		ADVICE=$(advice_lines)
		printf -v quoted '%q' "${DIR}"
		for text in "$@"; do
			assert_contains "${dir}, ${name}" "${text//@D@/"${quoted}"}" "${ADVICE}"
		done
	done
}
MUST_NAME="  The default entry of @D@/elilo.conf must name a kernel"
odd_advice "not understood meanwhile" 'printf "surprise\n" >>"${CONF}"' "${MUST_NAME}"
odd_advice "the whole file not understood" ': >"${CONF}"' "${MUST_NAME}"
odd_advice "other files" 'sed -i "s/vmlinuz\$/kernel/" "${CONF}"' "${MUST_NAME}"
odd_advice "another root" 'sed -i "s|/dev/sda2|/dev/sda1|" "${CONF}"' "${MUST_NAME}"
odd_advice "not installed" 'pkg_remove kernel-generic-7.3.7-x86_64-1' "${MUST_NAME}"
odd_advice "a changed file" 'printf "mine\n" >"${IMAGE}"' \
	"  @D@/vmlinuz is not the file that slack-update saw"
odd_advice "no initrd" 'rm "${INITRD_NEW}"' " @D@/vmlinuz" "/boot/initrd-7.3.7.img @D@/initrd.gz"
NONE="sed -i '/^elilo_/d' \"\${STATE}\""
odd_advice "unchecked, not understood" "${NONE}; printf 'surprise\\n' >>\"\${CONF}\"" "${MUST_NAME}"
odd_advice "unchecked, another kernel" "${NONE}" "${MUST_NAME}"
# A blank cannot be carried in a word of the point, so it is the point of before,
# with the text of before.
odd_advice "unchecked, not booted" \
	"${NONE}; cp \"\${KERNEL_NEW}\" \"\${IMAGE}\"; cp \"\${INITRD_NEW}\" \"\${INITRD}\"" "${MUST_NAME}" \
	'  The command "cmp FILE1 FILE2" prints nothing when two files are the same.'

# A point of a failed copy ends with what could not be removed; the advice is the
# one of the point without it. The names have blanks and parentheses.
for dir in "My  line 3 (x) boots is" "a is not a file of the EFI partition (b"; do
	odd_names "${dir}"
	FILES="/EFI/${dir}/vmlinuz:/EFI/${dir}/initrd.gz"
	printf -v quoted '%q' "${INITRD}.slack-update"
	fake rm 1 '*.slack-update' 'exit 1'
	printf 'ln -sf ../Other/vmlinuz %q\n' "${IMAGE}" >"${FIXTURE}/link"
	fake cmp 2 '*.slack-update' ". '${FIXTURE}/link'"
	check $'y\n'
	unfake
	assert_equal "${dir}, a link before the renames: the point" \
		"${NO_COPY} vmlinuz is not a file of the EFI partition (${quoted} could not be removed)" "${OUT##*$'\n'}"
	assert_contains "${dir}, a link before the renames: the advice" \
		"  When vmlinuz on the EFI partition is a link or a directory, move it away first." "$(advice_lines)"
done
# The advice of a kernel that is not there (above): the copy, and no word of a
# link or a directory.
ADVICE=$(OUT=${NOT_THERE_OUT} R=${NOT_THERE_R} VERDICT=failed FILES=/EFI/Slackware/vmlinuz:/EFI/Slackware/initrd.gz advice_lines)
assert_contains "no kernel on the EFI partition: the copy" \
	"  cp ${NOT_THERE_R}/boot/vmlinuz-7.3.7 ${NOT_THERE_R}/boot/efi/EFI/Slackware/vmlinuz"$'\n' "${ADVICE}"
assert_contains "no kernel on the EFI partition: the copy of the initrd" \
	"  cp ${NOT_THERE_R}/boot/initrd-7.3.7.img ${NOT_THERE_R}/boot/efi/EFI/Slackware/initrd.gz"$'\n' "${ADVICE}"
assert_equal "no kernel on the EFI partition: no link or directory" 0 \
	"$(grep -c 'link or a directory' <<<"${ADVICE}")"
# With a version in the name, a kernel that is not there is no copy to make under
# that name: the reason is the version, and the advice copies to the new names and
# asks for the edit.
versioned
rm "${DIR:?}/vmlinuz-7.3.4"
check $'y\n'
output_is "a version in the names, no kernel there" "failed
@R@/boot/efi/EFI/Slackware/vmlinuz-7.3.4 is not there yet: it must be a copy of @R@/boot/vmlinuz-7.3.7
@R@/boot/efi/EFI/Slackware/initrd-7.3.4.img is not a copy of @R@/boot/initrd-7.3.7.img
${NO_COPY} vmlinuz-7.3.4 has a version in its name, so @R@/boot/efi/EFI/Slackware/elilo.conf must name the new ones"
unchanged "a version in the names, no kernel there"
ADVICE=$(FILES=/EFI/Slackware/vmlinuz-7.3.4:/EFI/Slackware/initrd-7.3.4.img advice_lines)
assert_contains "a version in the names, no kernel there: the edit" \
	"replace vmlinuz-7.3.4 with vmlinuz-7.3.7 (image= line) and initrd-7.3.4.img with initrd-7.3.7.img (initrd= line)" "${ADVICE}"
assert_contains "a version in the names, no kernel there: the copy" \
	"  cp ${KERNEL_NEW} ${DIR}/"$'\n' "${ADVICE}"
assert_equal "a version in the names, no kernel there: no link or directory" 0 \
	"$(grep -c 'link or a directory' <<<"${ADVICE}")"
owing
check ''
VERDICT=failed FILES=/EFI/Slackware/vmlinuz:/EFI/Slackware/initrd.gz
ENDS=" (${INITRD}.slack-update ${LEFT} (${IMAGE}.slack-update could not be removed)"
for point in "my is not a file of the EFI partition (x).img" vmlinuz; do
	OUT+=$'\n'"${NO_COPY} ${point} is not a file of the EFI partition${ENDS}"
	assert_contains "two ends of a point, ${point}" \
		"  When ${point} on the EFI partition is a link or a directory, move it away first." "$(advice_lines)"
done
OUT+=$'\n'"${NO_COPY} another entry of elilo.conf has one of its files with another one${ENDS}"
assert_contains "another entry, with two ends of the point" \
	"  The other entry of elilo.conf that names one of these files" "$(advice_lines)"
assert_contains "another entry of an elilo-x86_64.conf alone, with two ends of the point" \
	"  The other entry of elilo-x86_64.conf that names one of these files" \
	"$(OUT=${OUT//"another entry of elilo.conf"/"another entry of elilo-x86_64.conf"} advice_lines)"
OUT+=$'\n'"${NO_COPY} vmlinuz-7.3.4 has a version in its name, so ${CONF} must name the new ones${ENDS}"
assert_contains "a version, with two ends of the point" \
	"  Then edit ${CONF}: its default entry must name the new files, vmlinuz-7.3.7 and initrd-7.3.7.img." \
	"$(advice_lines)"

# With versions in the names the commands name the directory.
for dir in "My Slackware" $'Sla\tck ware' "it's; x"; do
	odd_names "${dir}"
	mv "${IMAGE}" "${DIR}/vmlinuz-7.3.4"
	sed -i 's/=vmlinuz$/=vmlinuz-7.3.4/' "${CONF}"
	sed -i '/^elilo_/d' "${STATE}"
	FILES=""
	check ''
	ADVICE=$(advice_lines)
	assert_equal "${dir}, versions: unchecked" unchecked "${VERDICT}"
	assert_equal "${dir}, versions: no separator of points" 0 "$(grep -c '; ' <<<"${OUT}")"
	grep '^  cp ' <<<"${ADVICE}" >"${FIXTURE}/commands"
	bash "${FIXTURE}/commands"
	assert_equal "${dir}, versions: the commands copy" "kernel 7.3.7 initrd 7.3.7" \
		"$(cat "${DIR}/vmlinuz-7.3.7") $(cat "${DIR}/initrd-7.3.7.img")"
	words=$(sed -n 's/^  Then edit \(.*\): its default entry must name the new files, vmlinuz-7.3.7 and initrd-7.3.7.img\.$/\1/p' <<<"${ADVICE}")
	assert_equal "${dir}, versions: the file to edit" "${CONF}" \
		"$(bash -c "printf '%s' ${words}" 2>&1)"
done

# --- whole runs ---

# program SUB EXT CONTENT - write a file of the programmed fake slackpkg.
program() {
	printf '%s' "$3" >"${FAKE_SLACKPKG_DIR}/$1.$2"
}

# next_run - program a fake slackpkg in which every step does nothing.
next_run() {
	export FAKE_SLACKPKG_DIR="${FIXTURE}/fake"
	rm -rf "${FAKE_SLACKPKG_DIR}"
	mkdir -p "${FAKE_SLACKPKG_DIR}"
	program check-updates stdout $'Slackpkg: No updated packages since last check.\n'
	program clean-system.1 stdout $'Looking for packages to remove. Please wait... DONE\n\nNo packages match the pattern for clean-system\n'
	program clean-system.1 status 20
}

# new_run - a fresh fixture in which a run upgrades the kernel to 7.3.7, after
# which SCRIPT is run.
new_run() {
	fresh
	printf 'slackware64 slackpkg 16.0.1 noarch 1 slackpkg-16.0.1-noarch-1 ./slackware64/ap txz\n' \
		>>"${R}/var/lib/slackpkg/pkglist"
	next_run
	program upgrade-all run "R='${R}'; GENERIC='${GENERIC}'
$(declare -f pkg_add pkg_remove upgrade_kernel)
upgrade_kernel 7.3.7
${1:-}"
}

# run_with ANSWERS ARGS... - run "run ARGS" with ANSWERS on standard input.
run_with() {
	local answers=$1
	shift
	printf '%s' "${answers}" >"${FIXTURE}/answers"
	run_root run "$@" <"${FIXTURE}/answers"
}

# result - the exit code, the result of the run, its step, that of the check and
# whether a restart is needed.
result() {
	printf '%s %s %s %s %s\n' "${STATUS}" "$(state_get state)" "$(state_get step)" \
		"$(state_get result_kernel)" "$(state_get restart_needed)"
}

# by_hand - the path of the file with the commands of the last run.
by_hand() {
	local journal
	journal=$(state_get journal)
	printf '%s/kernel-by-hand.txt\n' "${journal%/*}"
}

# sums_of KERNEL INITRD - what elilo_sums of run-state is for them.
sums_of() {
	printf '%s:%s\n' "$(sha256sum <"$1" | cut -d ' ' -f 1)" "$(sha256sum <"$2" | cut -d ' ' -f 1)"
}

new_run
run_with $'y\ny\n'
assert_equal "run, yes: fixed, and a restart" "1 completed-with-warnings  fixed 1" "$(result)"
assert_equal "run, yes: the reason" "${OK_NEW#*$'\n'}" "$(state_get reason_kernel)"
assert_equal "run, yes: the sums of the new files" "$(sums_of "${KERNEL_NEW}" "${INITRD_NEW}")" \
	"$(state_get elilo_sums)"
assert_equal "run, yes: the package and the names" \
	"kernel-generic /EFI/Slackware/vmlinuz:/EFI/Slackware/initrd.gz" \
	"$(state_get elilo_package) $(state_get elilo_files)"
assert_equal "run, yes: no advice" 0 "$(printf '%s\n' "${ERR}" | grep -c -e 'by hand' -e '^  cp ')"
assert_equal "run, yes: no file of commands" no "$([ -e "$(by_hand)" ] && echo yes || echo no)"
# A backup of the new kernel, and a newer one that was installed without a run:
# the image is still that of kernel-generic.
pkg_add kernel-backup-7.3.7-x86_64-1 boot/vmlinuz-7.3.7 lib/modules/7.3.7/
pkg_remove kernel-generic-7.3.7-x86_64-1
pkg_add kernel-generic-7.3.8-x86_64-1 boot/vmlinuz-7.3.8 lib/modules/7.3.8/
mkdir "${R}/lib/modules/7.3.8"
printf 'kernel 7.3.8\n' >"${R}/boot/vmlinuz-7.3.8"
printf 'initrd 7.3.8\n' >"${R}/boot/initrd-7.3.8.img"
run_root --elilo-begin
assert_equal "run, yes: a later backup does not take the package over" kernel-generic \
	"$(state_get elilo_package)"

# No command of the copy keeps the run lock.
new_run
for name in cp sync cmp mv; do
	fake "${name}" 1 '*.slack-update' "ls -l /proc/\$\$/fd >>'${FIXTURE}/fds'"
done
run_with $'y\ny\n'
unfake
assert_equal "run, yes: the descriptors were seen" 4 "$(grep -c ' 0 -> ' "${FIXTURE}/fds")"
assert_equal "run, yes: no descriptor of the lock" 0 "$(grep -c -F "/slack-update/run.lock" "${FIXTURE}/fds")"

# No, and a second run with the old initrd gone from /boot.
new_run
run_with $'y\nn\n'
assert_equal "run, no: declined" "2 failed kernel declined 0" "$(result)"
DECLINED="the copy to the EFI partition was declined; "
POINTS="${IMAGE} is not a copy of ${KERNEL_NEW}; ${INITRD} is not a copy of ${INITRD_NEW}"
assert_equal "run, no: the reason" "${DECLINED}${POINTS}" "$(state_get reason_kernel)"
assert_equal "run, no: the sums stay" "$(sums_of "${IMAGE}" "${INITRD}")" "$(state_get elilo_sums)"
# What a failed or declined check says last: to check again before the restart.
AGAIN="When you are done, and before you restart the machine, run slack-update upgrade again, as yourself and not as root"
AGAIN_ROOT="${AGAIN} (with --sudo when you use sudo): it checks the kernel again."
AGAIN_USER="${AGAIN}: it checks the kernel again."
CMP_PRINTS="  cmp prints nothing when the files are the same. When it prints something, do not restart the machine: copy again."
# commands - the advice of a copy of both files.
commands() {
	cat <<END
  cp ${KERNEL_NEW} ${IMAGE}
  cp ${INITRD_NEW} ${INITRD}
  sync
  cmp ${KERNEL_NEW} ${IMAGE}
  cmp ${INITRD_NEW} ${INITRD}
${CMP_PRINTS}
END
}
assert_equal "run, no: the last lines are the commands" \
	"slack-update: To fix it by hand, as root:
$(commands)
slack-update: ${AGAIN_ROOT}
slack-update: These commands are also in $(by_hand)" "$(tail -n 9 <<<"${ERR}")"
assert_equal "run, no: no word of GRUB" 0 "$(printf '%s\n' "${OUT}${ERR}" | grep -c -i grub)"
assert_equal "run, no: the old initrd is gone from /boot" no \
	"$([ -e "${R}/boot/initrd-7.3.4.img" ] && echo yes || echo no)"
next_run
run_with $'y\ny\n' --accepted=reboot-pending
assert_contains "run after a no: it is owed" \
	"What ELILO boots is checked, also without a kernel change: the copy to the EFI partition was declined in the previous run." "${OUT}"
assert_equal "run after a no: fixed" "1 completed-with-warnings  fixed 1" "$(result)"
assert_equal "run after a no: the files" "kernel 7.3.7 initrd 7.3.7" "$(cat "${IMAGE}") $(cat "${INITRD}")"
next_run
run_with $'y\n' --accepted=reboot-pending
assert_equal "run after that: nothing to do" "0 completed  none 0" "$(result)"

# The second mv fails, and the next run offers what is left.
new_run
fake mv 2 '*.slack-update' 'exit 1'
run_with $'y\ny\n'
unfake
assert_equal "run, second mv: failed" "2 failed kernel failed 0" "$(result)"
assert_equal "run, second mv: the reason" \
	"${IMAGE} is not a copy of ${KERNEL_NEW}; mv failed: ${INITRD} is the new one and ${IMAGE} is still the old one" \
	"$(state_get reason_kernel)"
assert_equal "run, second mv: the command" "slack-update: To fix it by hand, as root:
  cp ${KERNEL_NEW} ${IMAGE}
  sync
  cmp ${KERNEL_NEW} ${IMAGE}
${CMP_PRINTS}
slack-update: ${AGAIN_ROOT}
slack-update: These commands are also in $(by_hand)" "$(tail -n 7 <<<"${ERR}")"
next_run
run_with $'y\ny\n' --accepted=reboot-pending
assert_equal "run after it: only the kernel is offered" \
	"The default entry of ${CONF} does not boot the installed kernel 7.3.7.
  ${KERNEL_NEW}  -> ${IMAGE}" "$(printf '%s\n' "${ERR}" | head -n 2)"
assert_equal "run after it: fixed" "1 completed-with-warnings  fixed 1" "$(result)"
assert_equal "run after it: the sums of both" "$(sums_of "${KERNEL_NEW}" "${INITRD_NEW}")" \
	"$(state_get elilo_sums)"
# The same, and the next run brings a newer kernel.
new_run
fake mv 2 '*.slack-update' 'exit 1'
run_with $'y\ny\n'
unfake
next_run
program upgrade-all run "R='${R}'; GENERIC=kernel-generic-7.3.7-x86_64-1
$(declare -f pkg_add pkg_remove upgrade_kernel)
upgrade_kernel 7.3.8"
run_with $'y\ny\n' --accepted=reboot-pending
assert_equal "run after a half copy, with a newer kernel: fixed" \
	"1 completed-with-warnings  fixed 1" "$(result)"
assert_equal "run after a half copy, with a newer kernel: the files" \
	"kernel 7.3.8 initrd 7.3.8" "$(cat "${IMAGE}") $(cat "${INITRD}")"

# --- signals ---

# run_background - start a run of which only the questions before the copy are
# answered, in a process group of its own, so that a signal reaches all of it as
# from a terminal. Sets BG, and BEFORE. Descriptor 5 is its terminal.
run_background() {
	BEFORE=$(esp_list)
	mkfifo "${FIXTURE}/in"
	set -m
	"${SLACK_UPDATE_ROOT_PHASE_BUILT}" run <"${FIXTURE}/in" \
		>"${FIXTURE}/out" 2>"${FIXTURE}/err" &
	BG=$!
	set +m
	exec 5>"${FIXTURE}/in"
	(printf 'y\n' >&5)
	wait_for_text "${FIXTURE}/err" 'now? [y/N]' || fail "the question of the copy" "not asked"
}

run_end() {
	exec 5>&-
	wait "${BG}"
	STATUS=$?
	ERR=$(cat "${FIXTURE}/err")
}
for signal in INT HUP TERM; do
	new_run
	run_background
	kill "-${signal}" -- "-${BG}"
	run_end
	assert_equal "SIG${signal} at the question: the run fails there" \
		"2 failed the kernel check did not finish" \
		"${STATUS} $(state_get result_kernel) $(state_get reason_kernel)"
	unchanged "SIG${signal} at the question"
	next_run
	run_with $'y\ny\n' --accepted=reboot-pending,run-interrupted
	assert_equal "SIG${signal} at the question: offered again" \
		"1 completed-with-warnings  fixed 1" "$(result)"
done
new_run
run_background
run_end
assert_equal "a closed standard input at the question: declined" "2 declined" \
	"${STATUS} $(state_get result_kernel)"
unchanged "a closed standard input at the question"

# in_copy NAME COMMAND NTH SIGNAL TARGET - a signal while the files are copied;
# the group of the run gets it, or the process that copies.
in_copy() {
	new_run
	fake "$2" "$3" '*.slack-update' "kill -$4 $5; sleep 0.3"
	run_background
	(printf 'y\n' >&5)
	run_end
	unfake
	assert_equal "$1: failed" "2 failed" "${STATUS} $(state_get result_kernel)"
	assert_equal "$1: the reason" "${POINTS//@R@/"${R}"}; no file was replaced: stopped by a signal" \
		"$(state_get reason_kernel)"
	unchanged "$1"
	next_run
	run_with $'y\ny\n' --accepted=reboot-pending,run-interrupted
	assert_equal "$1: offered again" "1 completed-with-warnings  fixed 1" "$(result)"
}
POINTS="${POINT_KERNEL}; ${POINT_INITRD}"
in_copy "SIGINT in the first cp" cp 1 INT 0
in_copy "SIGINT in the second cp" cp 2 INT 0
in_copy "SIGHUP in the second cp" cp 2 HUP 0
in_copy "SIGTERM in the second sync" sync 2 TERM 0
in_copy "SIGINT in the last cmp" cmp 2 INT 0
in_copy "SIGTERM to the process that copies" cp 2 TERM '"${PPID}"'

# state_of_run - run-state without what differs from one run to the next.
state_of_run() {
	sed -e '/^started=/d' -e '/^ended=/d' -e '/^journal=/d' -e "s|${R}||g" "${STATE}"
}

# in_rename NTH SIGNAL - a signal at a rename: both are done.
in_rename() {
	new_run
	fake mv "$1" '*.slack-update' "kill -$2 0"
	run_background
	(printf 'y\n' >&5)
	run_end
	unfake
	assert_equal "SIG$2 in rename $1: both files" "kernel 7.3.7 initrd 7.3.7" \
		"$(cat "${IMAGE}") $(cat "${INITRD}")"
	assert_equal "SIG$2 in rename $1: fixed" fixed "$(state_get result_kernel)"
	assert_equal "SIG$2 in rename $1: nothing is left" "" "$(left)"
	IN_RENAME=$(state_of_run)
}
for signal in INT TERM HUP; do
	in_rename 1 "${signal}"
	in_rename 2 "${signal}"
done

# fake_when COMMAND CONDITION SIGNAL - a COMMAND that, once, when CONDITION (a
# command) holds, sends SIGNAL to the whole group and waits a little, so that it
# is ended by it unless it is ignored; else it does what the real one does.
fake_when() {
	local real
	real=$(PATH=${TEST_PATH} command -v "$1")
	mkdir -p "${FIXTURE}/bin"
	cat >"${FIXTURE}/bin/$1" <<END
#!/bin/bash
if [ ! -e '${FIXTURE}/bin/sent' ] && $2; then
	: >'${FIXTURE}/bin/sent'
	kill -$3 0
	sleep 0.3
fi
exec ${real} "\$@"
END
	chmod 755 "${FIXTURE}/bin/$1"
	PATH=${FIXTURE}/bin:${TEST_PATH}
}

# sent - whether the signal of fake_when was sent.
sent() {
	[ -e "${FIXTURE}/bin/sent" ] && echo sent || echo "not sent"
}

# after_yes COMMAND SIGNAL - a signal after the yes, in a COMMAND that looks at
# what there is before the first cp: nothing is copied, and the next run offers it
# again.
after_yes() {
	local name="SIG$2 in $1 after the yes"
	new_run
	fake_when "$1" "[ -e '${FIXTURE}/answered' ]" "$2"
	run_background
	: >"${FIXTURE}/answered"
	(printf 'y\n' >&5)
	run_end
	assert_equal "${name}: it came" "sent" "$(sent)"
	assert_equal "${name}: failed" "2 failed" "${STATUS} $(state_get result_kernel)"
	case "$(state_get reason_kernel)" in
	"${POINTS//@R@/"${R}"}; nothing was copied: stopped by a signal" | \
		"${POINTS//@R@/"${R}"}; no file was replaced: stopped by a signal")
		pass "${name}: the reason"
		;;
	*) fail "${name}: the reason" "$(state_get reason_kernel)" ;;
	esac
	unfake
	unchanged "${name}"
	next_run
	run_with $'y\ny\n' --accepted=reboot-pending,run-interrupted
	assert_equal "${name}: offered again" "1 completed-with-warnings  fixed 1" "$(result)"
}
for signal in INT TERM HUP; do
	for name in grep cmp sha256sum stat; do
		after_yes "${name}" "${signal}"
	done
done

# after_rename COMMAND SIGNAL - a signal after the last rename, in a COMMAND that
# the check after the copy runs: the files are right, and that is the verdict.
after_rename() {
	local name="SIG$2 in $1 after the renames"
	new_run
	fake_when "$1" "/usr/bin/grep -q '7\.3\.7' '${IMAGE}'" "$2"
	run_background
	(printf 'y\n' >&5)
	run_end
	assert_equal "${name}: it came" "sent" "$(sent)"
	unfake
	assert_equal "${name}: both files" "kernel 7.3.7 initrd 7.3.7" \
		"$(cat "${IMAGE}") $(cat "${INITRD}")"
	assert_equal "${name}: fixed" "fixed ${OK_NEW#*$'\n'}" \
		"$(state_get result_kernel) $(state_get reason_kernel)"
	assert_equal "${name}: a restart" 1 "$(state_get restart_needed)"
	assert_equal "${name}: the sums of the new files" "$(sums_of "${KERNEL_NEW}" "${INITRD_NEW}")" \
		"$(state_get elilo_sums)"
	assert_equal "${name}: nothing is left" "" "$(left)"
	assert_equal "${name}: the run ends as after a signal in a rename" "${IN_RENAME}" "$(state_of_run)"
	next_run
	run_with $'y\n' --accepted=reboot-pending,run-interrupted
	assert_equal "${name}: the next run has nothing to do" "0 completed  none 0" "$(result)"
}
for signal in INT TERM HUP; do
	for name in sync grep cmp; do
		after_rename "${name}" "${signal}"
	done
done

# A signal in what root_step_kernel does after the verdict.
new_run
fake_when sha256sum "/usr/bin/grep -q '7\.3\.7' '${IMAGE}'" INT
run_background
(printf 'y\n' >&5)
run_end
assert_equal "SIGINT in the sums after fixed: it came" sent "$(sent)"
unfake
assert_equal "SIGINT in the sums after fixed" "fixed $(sums_of "${KERNEL_NEW}" "${INITRD_NEW}")" \
	"$(state_get result_kernel) $(state_get elilo_sums)"

# in_write NAME COMMAND CONDITION ANSWER SIGNAL EXPECTED - a signal in a write of
# run-state, in COMMAND (stat, chmod or mv) of a copy of the root phase that takes
# stat from PATH, when CONDITION holds: what was printed is in run-state in the end.
in_write() {
	local name="SIG$5 in $2, $1"
	sed 's|/usr/bin/stat|stat|g' "${SLACK_UPDATE_ROOT_PHASE_BUILT}" >"${FIXTURE}/root-phase"
	chmod 755 "${FIXTURE}/root-phase"
	fake_when "$2" "$3" "$5"
	# Only for a file of the state directory.
	sed -i "s|^if \[|case \"\$*\" in */var/lib/slack-update*) ;; *) exec $(PATH=${TEST_PATH} command -v "$2") \"\$@\" ;; esac\nif [|" \
		"${FIXTURE}/bin/$2"
	SLACK_UPDATE_ROOT_PHASE_BUILT="${FIXTURE}/root-phase" run_background
	(printf '%s\n' "$4" >&5)
	run_end
	assert_equal "${name}: it came" sent "$(sent)"
	unfake
	assert_equal "${name}: run-state" "$6" "$(state_get state) $(state_get result_kernel)"
	assert_contains "${name}: it is what was printed" \
		"kernel: $(state_get result_kernel) ($(state_get reason_kernel))" "$(cat "${FIXTURE}/out")"
	assert_equal "${name}: nothing is left" "run-state run.lock" \
		"$(cd "${R}/var/lib/slack-update" && printf '%s\n' run* | LC_ALL=C sort | paste -sd ' ')"
}
# The journal has its line just after the verdict, before run-state has it.
LOG_KERNEL="/usr/bin/grep -q -s kernel.and.bootloader.check"
for signal in INT TERM HUP; do
	for name in stat chmod mv; do
		new_run
		in_write "a no" "${name}" "${LOG_KERNEL} ${R}/var/log/slack-update/run-*/journal" n "${signal}" "failed declined"
		next_run
		run_with $'y\ny\n' --accepted=reboot-pending,run-interrupted
		assert_equal "SIG${signal} in ${name}, a no: the next run" "1 completed-with-warnings  fixed 1" "$(result)"
		new_run
		in_write "a yes" "${name}" "${LOG_KERNEL} ${R}/var/log/slack-update/run-*/journal" y "${signal}" "completed-with-warnings fixed"
		assert_equal "SIG${signal} in ${name}, a yes: the sums" "$(sums_of "${KERNEL_NEW}" "${INITRD_NEW}")" "$(state_get elilo_sums)"
	done
	new_run
	in_write "the sums" mv "/usr/bin/grep -q ^result_kernel=fixed ${STATE}" y "${signal}" "completed-with-warnings fixed"
	assert_equal "SIG${signal}, the sums: they are written" "$(sums_of "${KERNEL_NEW}" "${INITRD_NEW}")" "$(state_get elilo_sums)"
	new_run
	in_write "the last write" chmod "/usr/bin/grep -q -s ^ended= ${R}/var/lib/slack-update/run-state.tmp.*" y "${signal}" "completed-with-warnings fixed"
done

# While what was copied is removed after a failure.
new_run
fake cp 2 '*.slack-update' 'exit 1'
fake rm 1 '*.slack-update' 'kill -INT 0'
run_background
(printf 'y\n' >&5)
run_end
unfake
assert_equal "SIGINT while the copies are removed" "failed " "$(state_get result_kernel) $(left)"
unchanged "SIGINT while the copies are removed"

# --- what the user reads ---

# summary_of - run the front end with a no to the copy; SUMMARY is its summary.
summary_of() {
	export SLACK_UPDATE_ROOT_PHASE=${SLACK_UPDATE_ROOT_PHASE_BUILT}
	mkdir -p "${FIXTURE}/ldd" "${R}/var/log/pkgtools/removed_packages"
	export FAKE_LDD_DIR="${FIXTURE}/ldd"
	export SLACK_UPDATE_PKG_DB="${PKGS}"
	export SLACK_UPDATE_STOCK_LIST="${R}/var/lib/slackpkg/pkglist"
	export SLACK_UPDATE_REMOVED_DB="${R}/var/log/pkgtools/removed_packages"
	export SLACK_UPDATE_LDD="${tests_dir}/fake-ldd.sh"
	printf 'y\nn\n\n' >"${FIXTURE}/answers"
	run_cycle upgrade <"${FIXTURE}/answers"
	SUMMARY=$(printf '%s\n' "${OUT}" | sed -n '/^==> Summary of the run$/,$p')
	# From the first line about the kernel to the breakage check.
	ADVICE=$(printf '%s\n' "${SUMMARY}" | sed -n '/^To fix it by hand\|^Before you restart\|^What slack-update found/,/^Check the points\|^$/p')
}

# advice NAME TEXT... - the advice of the summary has each TEXT, with @R@ for the
# fake root, the root phase gives the same lines, and nothing is said of GRUB.
advice() {
	local name=$1 text
	shift
	for text in "$@"; do
		assert_contains "${name}: the summary" "${text//@R@/"${R}"}" "${ADVICE}"
	done
	assert_equal "${name}: no word of GRUB" 0 "$(printf '%s\n' "${OUT}${ERR}" | grep -c -i grub)"
	# Only the summary knows how the run was started: its line about running
	# slack-update upgrade again differs.
	text=$(printf '%s\n' "${ADVICE}" | grep '^  ' | grep -v -F 'as yourself and not as root')
	assert_contains "${name}: the same lines in the root phase" "${text}" "${ERR}"
}

# no_cp NAME - the advice has no cp.
no_cp() {
	assert_equal "$1: no cp" 0 "$(printf '%s\n' "${ADVICE}" | grep -c '^  cp ')"
}
MUST="must name a kernel that is the same as an installed /boot/vmlinuz-VERSION whose /lib/modules/VERSION is there, and its initrd, when it has one, must be the same as /boot/initrd-VERSION.img"
CP_KERNEL="  cp @R@/boot/vmlinuz-7.3.7 @R@/boot/efi/EFI/Slackware/vmlinuz"
CP_INITRD="  cp @R@/boot/initrd-7.3.7.img @R@/boot/efi/EFI/Slackware/initrd.gz"

new_run
summary_of
assert_contains "summary, declined: what is wrong" "What is wrong:
  - ${IMAGE} is not a copy of ${KERNEL_NEW}
  - ${INITRD} is not a copy of ${INITRD_NEW}
To fix it by hand, as root:
$(commands)
${AGAIN_USER}
These commands are also in $(by_hand)

" "${SUMMARY}"
assert_equal "summary, declined: nothing is missing" 0 "$(printf '%s\n' "${SUMMARY}" | grep -c 'missing')"
advice "summary, declined" "${CP_KERNEL}" "${CP_INITRD}"

new_run
esp_mount ro,relatime
summary_of
advice "summary, read-only" "  mount -o remount,rw /boot/efi
${CP_KERNEL}
${CP_INITRD}"

new_run
ln -sf ../Other/vmlinuz "${IMAGE}"
cp "${R}/boot/vmlinuz-7.3.4" "${ESP}/EFI/Other/vmlinuz"
summary_of
assert_equal "summary, a link: failed" failed "$(state_get result_kernel)"
advice "summary, a link" "move it away first" "${CP_KERNEL}"

new_run 'printf "mine\n" >"${R}/boot/efi/EFI/Slackware/initrd.gz"'
summary_of
advice "summary, a file of the user" "keep it under another name first" "${CP_KERNEL}
${CP_INITRD}"

new_run
printf 'image=vmlinuz\n\tlabel=two\n\tinitrd=other.gz\n' >>"${CONF}"
summary_of
advice "summary, another entry" "The other entry of elilo.conf" "${CP_KERNEL}"

new_run
sed -i -e "s/=vmlinuz$/=vmlinuz-7.3.4/" -e "s/=initrd\.gz/=initrd-7.3.4.img/" "${CONF}"
mv "${IMAGE}" "${DIR}/vmlinuz-7.3.4"
mv "${INITRD}" "${DIR}/initrd-7.3.4.img"
sed -i "s/vmlinuz/vmlinuz-7.3.4/" "${R}/proc/cmdline"
summary_of
advice "summary, versions in the names" "  cp @R@/boot/vmlinuz-7.3.7 @R@/boot/efi/EFI/Slackware/
  cp @R@/boot/initrd-7.3.7.img @R@/boot/efi/EFI/Slackware/
  sync
  cmp @R@/boot/vmlinuz-7.3.7 @R@/boot/efi/EFI/Slackware/vmlinuz-7.3.7
  cmp @R@/boot/initrd-7.3.7.img @R@/boot/efi/EFI/Slackware/initrd-7.3.7.img
${CMP_PRINTS}
  Then edit @R@/boot/efi/EFI/Slackware/elilo.conf: its default entry must name the new files, vmlinuz-7.3.7 and initrd-7.3.7.img."

new_run 'rm "${R}/boot/initrd-7.3.7.img"'
summary_of
advice "summary, no initrd" "  geninitrd @R@/boot/vmlinuz-7.3.7
    makes @R@/boot/initrd-7.3.7.img
${CP_KERNEL}
${CP_INITRD}"

new_run "rm \"\${R}/boot/vmlinuz-7.3.7\""
summary_of
advice "summary, no kernel" "  slackpkg reinstall kernel-generic" \
	"Then, before you restart the machine, run slack-update upgrade again, as yourself and not as root: it checks the kernel again and offers the copy."
no_cp "summary, no kernel"

new_run "rmdir \"\${R}/lib/modules/7.3.7\""
summary_of
advice "summary, no modules" "  slackpkg reinstall kernel-generic" "${CP_KERNEL}"

new_run "pkg_remove kernel-generic-7.3.7-x86_64-1"
summary_of
advice "summary, not installed any more" "${CONF} ${MUST}" "  slackpkg install kernel-generic
    installs the package again; so does installpkg with the file of the package" \
	"Then, before you restart the machine, run slack-update upgrade again, as yourself and not as root: it checks the kernel again and offers the copy."
no_cp "summary, not installed any more"

new_run "pkg_add kernel-generic-7.3.8-x86_64-1 boot/vmlinuz-7.3.8 lib/modules/7.3.8/"
summary_of
advice "summary, two packages" "  ls -d ${PKGS}/kernel-generic-*" "removepkg"
no_cp "summary, two packages"

new_run "sed -i '/lib.modules/d' \"\${R}/var/lib/pkgtools/packages/kernel-generic-7.3.7-x86_64-1\""
summary_of
advice "summary, no version" "  slackpkg reinstall kernel-generic"
no_cp "summary, no version"

new_run "sed -i '/efi/d' \"\${R}/proc/self/mountinfo\""
summary_of
advice "summary, not recognised" "  mount /boot/efi"
no_cp "summary, not recognised"

new_run "sed -i 's/vmlinuz\$/kernel/' \"\${R}/boot/efi/EFI/Slackware/elilo.conf\""
summary_of
advice "summary, other files" "The next run of slack-update upgrade looks at the new names." "${CONF} ${MUST}"
no_cp "summary, other files"

new_run "sed -i 's|/dev/sda2|/dev/sda1|' \"\${R}/boot/efi/EFI/Slackware/elilo.conf\""
summary_of
advice "summary, another root" "its root= must be the root file system of this system" "${CONF} ${MUST}"
no_cp "summary, another root"

new_run "printf 'surprise\n' >>\"\${R}/boot/efi/EFI/Slackware/elilo.conf\""
summary_of
assert_equal "summary, not understood meanwhile: failed" failed "$(state_get result_kernel)"
assert_contains "summary, not understood meanwhile: the line and why" \
	"  - ${CONF} changed meanwhile: line 10 is not understood (unknown option 'surprise')" "${SUMMARY}"
advice "summary, not understood meanwhile" "${CONF} ${MUST}"
no_cp "summary, not understood meanwhile"

# Only the EFI partition is full.
new_run
cat >"${FIXTURE}/df" <<END
#!/bin/bash
[ "\${2}" != '${ESP}' ] || FAKE_DF_FREE=1024
export FAKE_DF_FREE
exec '${SLACK_UPDATE_DF}' "\$@"
END
chmod 755 "${FIXTURE}/df"
SLACK_UPDATE_DF="${FIXTURE}/df" run_with $'y\ny\n'
assert_equal "run, no space: failed" "2 failed kernel failed 0" "$(result)"
assert_contains "run, no space: the reason" \
	"; no file was replaced: 1025 KiB are needed on /boot/efi and 1024 KiB are free" "$(state_get reason_kernel)"
assert_contains "run, no space: the advice" "  df -h /boot/efi" "${ERR}"

# A check that did not finish.
new_run
run_background
kill -TERM -- "-${BG}"
run_end
assert_contains "the check did not finish: what must be true" "The default entry of elilo.conf (elilo-x86_64.conf when it is alone) ${MUST}" "${ERR}"
assert_equal "the check did not finish: no word of GRUB" 0 "$(printf '%s\n' "${ERR}" | grep -c -i grub)"

# --- unchecked ---

# unfollowed SCRIPT - a run whose image follows none.
unfollowed() {
	new_run "${1:-}"
	sed -i 's/^\( *append="\).*$/\1ro"/' "${CONF}"
}
WARNING="slack-update does not know the kernel that ELILO boots"
CASE="In case it should follow the kernel of Slackware"
unfollowed
summary_of
assert_equal "unchecked: a warning" "1 unchecked" "${STATUS} $(state_get result_kernel)"
assert_contains "unchecked: the summary" "${WARNING}:
  - what the default entry of ${CONF} boots is not the kernel of an installed package with its modules and initrd
Before you restart the machine, check this, as root:
  The default entry of ${CONF} ${MUST}" "${SUMMARY}"
advice "unchecked" "${CASE}" "${CP_KERNEL}
${CP_INITRD}"
assert_equal "unchecked: no failure, but of a copy that differs" 0 \
	"$(printf '%s\n' "${SUMMARY//"${CMP_PRINTS}"/}" | grep -c -i -e 'do not restart' -e 'failed' -e 'by hand')"
assert_equal "unchecked: the reason" \
	"what the default entry of ${CONF} boots is not the kernel of an installed package with its modules and initrd; ${IMAGE} is not a copy of ${KERNEL_NEW}; ${INITRD} is not a copy of ${INITRD_NEW}" \
	"$(state_get reason_kernel)"
assert_equal "unchecked: nothing is asked" 0 "$(printf '%s\n' "${OUT}${ERR}" | grep -c 'Copy these files')"

unfollowed
sed -i -e "s/=vmlinuz$/=vmlinuz-7.3.4/" "${CONF}"
mv "${IMAGE}" "${DIR}/vmlinuz-7.3.4"
summary_of
advice "unchecked, a version in a name" "${CASE}" "  cp @R@/boot/vmlinuz-7.3.7 @R@/boot/efi/EFI/Slackware/
  cp @R@/boot/initrd-7.3.7.img @R@/boot/efi/EFI/Slackware/
  sync
  cmp @R@/boot/vmlinuz-7.3.7 @R@/boot/efi/EFI/Slackware/vmlinuz-7.3.7
  cmp @R@/boot/initrd-7.3.7.img @R@/boot/efi/EFI/Slackware/initrd-7.3.7.img
${CMP_PRINTS}
  Then edit @R@/boot/efi/EFI/Slackware/elilo.conf"

# A file of the entry that is not there is no more wrong than one that differs: it
# is not in the list, and the advice copies it, with no word of a link.
unfollowed
rm "${INITRD:?}"
summary_of
assert_equal "unchecked, an initrd that is not there: the result" unchecked "$(state_get result_kernel)"
assert_contains "unchecked, an initrd that is not there: the reason" \
	"; ${INITRD} is not there yet: it must be a copy of ${INITRD_NEW}" "$(state_get reason_kernel)"
assert_equal "unchecked, an initrd that is not there: the list" 0 \
	"$(printf '%s\n' "${SUMMARY}" | grep -c -e '^  - .*is not there yet' -e '^  - slack-update does not copy')"
advice "unchecked, an initrd that is not there" "${CASE}" "${CP_KERNEL}
${CP_INITRD}"
assert_equal "unchecked, an initrd that is not there: no link or directory" 0 \
	"$(printf '%s\n' "${ADVICE}" | grep -c 'link or a directory')"
unfollowed
sed -i '/initrd/d' "${CONF}"
summary_of
advice "unchecked, no initrd" "${CP_KERNEL}"
REPLACE="  These commands replace files that can be your own, such as a kernel or an initrd that you put there yourself: keep them under other names first when you need them."
NO_INITRD="That entry names no initrd, and the kernel of Slackware may need one: without it the machine may not start. In that case copy the initrd too, and add the line initrd=initrd-7.3.7.img below its image= line in"
advice "unchecked, no initrd: what it may need" "${CASE}" "  ${NO_INITRD} ${CONF}.
${REPLACE}
${CP_KERNEL}
  cp @R@/boot/initrd-7.3.7.img @R@/boot/efi/EFI/Slackware/"
assert_equal "unchecked, no initrd: the list" 0 \
	"$(printf '%s\n' "${SUMMARY}" | grep -c '^  - .*names no initrd')"
unfollowed 'rm "${R}/boot/initrd-7.3.7.img"'
sed -i '/initrd/d' "${CONF}"
summary_of
advice "unchecked, no initrd in either place" "${NO_INITRD} ${CONF}." "  geninitrd @R@/boot/vmlinuz-7.3.7
    makes @R@/boot/initrd-7.3.7.img
  cp @R@/boot/initrd-7.3.7.img @R@/boot/efi/EFI/Slackware/
  sync
  cmp @R@/boot/vmlinuz-7.3.7 @R@/boot/efi/EFI/Slackware/vmlinuz
  cmp @R@/boot/initrd-7.3.7.img @R@/boot/efi/EFI/Slackware/initrd-7.3.7.img"

# The reason is one point of the list.
unfollowed
sed -i 's/initrd\.gz/a;b/' "${CONF}"
summary_of
assert_contains "unchecked, a ; in a file name" \
	"  - ${CONF} line 7 is not understood (a file name with a colon, a semicolon or .. in it)
Before" "${SUMMARY}"

# unchecked_no_cp NAME SCRIPT - the target cannot be told, or is not whole.
unchecked_no_cp() {
	unfollowed "$2"
	summary_of
	assert_equal "unchecked, $1: the result" unchecked "$(state_get result_kernel)"
	advice "unchecked, $1" "${CONF} ${MUST}"
	no_cp "unchecked, $1"
	assert_equal "unchecked, $1: no case" 0 "$(printf '%s\n' "${ADVICE}" | grep -c 'In case')"
}
unchecked_no_cp "no kernel-generic" "pkg_remove kernel-generic-7.3.7-x86_64-1"
unchecked_no_cp "no new initrd" 'rm "${R}/boot/initrd-7.3.7.img"'
unchecked_no_cp "an empty kernel" ': >"${R}/boot/vmlinuz-7.3.7"'
unchecked_no_cp "no modules" 'rmdir "${R}/lib/modules/7.3.7"'
new_run
sed -i 's|/dev/sda2|/dev/sda1|' "${CONF}"
summary_of
assert_equal "unchecked, another system: the result" unchecked "$(state_get result_kernel)"
no_cp "unchecked, another system"

new_run
printf 'surprise\n' >>"${CONF}"
summary_of
assert_equal "unchecked, not understood: the result" unchecked "$(state_get result_kernel)"
assert_contains "unchecked, not understood: the line and why" \
	"  - ${CONF} line 10 is not understood (unknown option 'surprise')" "${SUMMARY}"
advice "unchecked, not understood" "${CONF} ${MUST}"
no_cp "unchecked, not understood"

# A line of elilo.conf is no command.
new_run
printf 'x is not a copy of y\n' >>"${CONF}"
summary_of
no_cp "unchecked, a line like a point"

# --- the commands of odd names ---
for name in "a; b" "it's" 'x is not a copy of y'; do
	new_run
	odd_names "${name}"
	printf 'slackware64 slackpkg 16.0.1 noarch 1 slackpkg-16.0.1-noarch-1 ./slackware64/ap txz\n' \
		>>"${R}/var/lib/slackpkg/pkglist"
	next_run
	sed -i -e 's/^state=.*/state=failed/' -e '$a result_kernel=failed' "${STATE}"
	export FAKE_UNAME_R=7.3.7
	summary_of
	export FAKE_UNAME_R=7.3.4
	assert_equal "commands, directory '${name}': declined" declined "$(state_get result_kernel)"
	printf '%s\n' "${ADVICE}" | grep '^  cp ' >"${FIXTURE}/commands"
	assert_equal "commands, directory '${name}': two" 2 "$(wc -l <"${FIXTURE}/commands")"
	bash "${FIXTURE}/commands"
	assert_equal "commands, directory '${name}': they copy" "kernel 7.3.7 initrd 7.3.7" \
		"$(cat "${IMAGE}") $(cat "${INITRD}")"
done

# --- the file with the commands ---

# file_ok NAME - the file of the last run can be pasted: text is comments, and the
# first lines are; both phases name it, with the words for FILE_WORDS.
file_ok() {
	FILE=$(by_hand)
	assert_equal "$1: the file, its mode" "regular file 644" "$(LC_ALL=C stat -c '%F %a' "${FILE}" 2>&1)"
	assert_equal "$1: the first lines are comments" 5 "$(head -n 5 "${FILE}" | grep -c '^# ')"
	assert_contains "$1: the run" "${FILE%/*}" "$(head -n 5 "${FILE}")"
	assert_contains "$1: root" "need root" "$(head -n 5 "${FILE}")"
	assert_equal "$1: no line is empty, or begins with a blank or with slack-update" 0 \
		"$(grep -c -E '^([[:blank:]]|$|slack-update)' "${FILE}")"
	assert_equal "$1: the first words of the commands" "$2" \
		"$(grep -v '^# ' "${FILE}" | cut -d ' ' -f 1 | tr '\n' ' ' | sed 's/ $//')"
	assert_equal "$1: no control character" 0 "$(LC_ALL=C grep -c '[^[:print:]]' "${FILE}")"
	assert_contains "$1: the root phase names it" "slack-update: ${FILE_WORDS} ${FILE}" "${ERR}"
	assert_contains "$1: the summary names it" $'\n'"${FILE_WORDS} ${FILE}" "${SUMMARY}"
}

# paste_file NAME - run the file, as root would paste it: nothing is printed.
paste_file() {
	mkdir -p "${FIXTURE}/stub"
	printf '#!/bin/sh\nexit 0\n' >"${FIXTURE}/stub/sync"
	printf '#!/bin/sh\nprintf "initrd 7.3.7\\n" >%q/boot/initrd-7.3.7.img\n' "${R}" >"${FIXTURE}/stub/geninitrd"
	chmod 755 "${FIXTURE}/stub"/*
	assert_equal "$1: the commands print nothing, and all succeed" "0" \
		"$(PATH="${FIXTURE}/stub:${PATH}" bash -e "${FILE}" 2>&1)$?"
}
FILE_WORDS="These commands are also in"
new_run
summary_of
file_ok "the file, declined" "cp cp sync cmp cmp"
paste_file "the file, declined"
assert_equal "the file, declined: the files" "kernel 7.3.7 initrd 7.3.7" "$(cat "${IMAGE}") $(cat "${INITRD}")"
assert_contains "the file, declined: do not restart" "# Do not restart the machine" "$(cat "${FILE}")"
# With a difference it says so.
printf "Kernel 7.3.7\n" >"${IMAGE}"
assert_contains "the file, a file that differs: cmp prints" "differ" \
	"$(LC_ALL=C PATH="${FIXTURE}/stub:${PATH}" bash <(grep -v '^cp ' "${FILE}") 2>&1)"

new_run
sed -i -e "s/=vmlinuz$/=vmlinuz-7.3.4/" -e "s/=initrd\.gz/=initrd-7.3.4.img/" "${CONF}"
mv "${IMAGE}" "${DIR}/vmlinuz-7.3.4"
mv "${INITRD}" "${DIR}/initrd-7.3.4.img"
sed -i "s/vmlinuz/vmlinuz-7.3.4/" "${R}/proc/cmdline"
summary_of
file_ok "the file, versions in the names" "cp cp sync cmp cmp"
paste_file "the file, versions in the names"
assert_equal "the file, versions in the names: the files" "kernel 7.3.7 initrd 7.3.7" \
	"$(cat "${DIR}/vmlinuz-7.3.7") $(cat "${DIR}/initrd-7.3.7.img")"
assert_contains "the file, versions in the names: elilo.conf" "# Then edit ${CONF}: " "$(cat "${FILE}")"

new_run 'rm "${R}/boot/initrd-7.3.7.img"'
summary_of
file_ok "the file, no initrd" "geninitrd cp cp sync cmp cmp"
paste_file "the file, no initrd"
assert_equal "the file, no initrd: the files" "kernel 7.3.7 initrd 7.3.7" "$(cat "${IMAGE}") $(cat "${INITRD}")"

unfollowed
summary_of
file_ok "the file, unchecked" "cp cp sync cmp cmp"
assert_equal "the file, unchecked: no failure" 0 "$(grep -c -i -e '^# do not restart the machine' -e failed "${FILE}")"
paste_file "the file, unchecked"
assert_equal "the file, unchecked: the files" "kernel 7.3.7 initrd 7.3.7" "$(cat "${IMAGE}") $(cat "${INITRD}")"
unfollowed 'rm "${R}/boot/initrd-7.3.7.img"'
sed -i '/initrd/d' "${CONF}"
summary_of
file_ok "the file, unchecked, no initrd in either place" "cp geninitrd cp sync cmp cmp"
paste_file "the file, unchecked, no initrd in either place"
assert_equal "the file, unchecked, no initrd in either place: the files" "kernel 7.3.7 initrd 7.3.7" \
	"$(cat "${IMAGE}") $(cat "${DIR}/initrd-7.3.7.img")"

for name in "My Slackware" "it's \$(touch x); y" '# x' "a!b"; do
	new_run
	odd_names "${name}"
	printf 'slackware64 slackpkg 16.0.1 noarch 1 slackpkg-16.0.1-noarch-1 ./slackware64/ap txz\n' \
		>>"${R}/var/lib/slackpkg/pkglist"
	next_run
	sed -i -e 's/^state=.*/state=failed/' -e '$a result_kernel=failed' "${STATE}"
	export FAKE_UNAME_R=7.3.7
	summary_of
	export FAKE_UNAME_R=7.3.4
	file_ok "the file, directory '${name}'" "cp cp sync cmp cmp"
	paste_file "the file, directory '${name}'"
	assert_equal "the file, directory '${name}': the files" "kernel 7.3.7 initrd 7.3.7" \
		"$(cat "${IMAGE}") $(cat "${INITRD}")"
done

# before FILE COMMAND - the line of FILE before the first COMMAND.
before() {
	grep -B 1 -m 1 -e "^$2" "$1" | head -n 1
}
ASKS="# The next command asks questions. Run it ALONE, and paste what is below it only after it has ended."
new_run "rmdir \"\${R}/lib/modules/7.3.7\""
summary_of
file_ok "the file, no modules" "slackpkg cp cp sync cmp cmp"
assert_equal "the file, no modules: the line before slackpkg" "${ASKS}" "$(before "${FILE}" 'slackpkg reinstall kernel-generic')"
assert_equal "the file, no modules: the line is not on the screen" 0 "$(printf '%s\n' "${OUT}${ERR}" | grep -c 'Run it ALONE')"
new_run "pkg_remove kernel-generic-7.3.7-x86_64-1"
summary_of
file_ok "the file, not installed any more" "slackpkg"
assert_equal "the file, not installed any more: the line before slackpkg" "${ASKS}" "$(before "${FILE}" 'slackpkg install kernel-generic')"

# What has to be known before a cp is right before it.
new_run 'printf "mine\n" >"${R}/boot/efi/EFI/Slackware/vmlinuz"'
summary_of
file_ok "the file, a file of the user" "cp cp sync cmp cmp"
assert_equal "the file, a file of the user: the line before cp" \
	"# ${IMAGE} is not the file that slack-update saw: the command below replaces it, so keep it under another name first when you need it." \
	"$(before "${FILE}" 'cp ')"
unfollowed
summary_of
assert_equal "the file, unchecked: the line before cp" \
	"# These commands replace files that can be your own, such as a kernel or an initrd that you put there yourself: keep them under other names first when you need them." \
	"$(before "$(by_hand)" 'cp ')"
new_run
ln -sf ../Other/vmlinuz "${IMAGE}"
cp "${R}/boot/vmlinuz-7.3.4" "${ESP}/EFI/Other/vmlinuz"
summary_of
file_ok "the file, a link" "cp cp sync cmp cmp"
assert_equal "the file, a link: the line before cp" \
	"# When vmlinuz on the EFI partition is a link or a directory, move it away first. cp would write through the link, or into the directory, and cmp would then show no difference with the file behind a link." \
	"$(before "${FILE}" 'cp ')"

new_run
esp_mount ro,relatime
summary_of
file_ok "the file, read-only" "mount cp cp sync cmp cmp"

# Comments only where there is no command.
FILE_WORDS="This text is also in"
new_run
run_background
kill -TERM -- "-${BG}"
run_end
assert_equal "the file, the check did not finish: comments only" 0 "$(grep -c -v '^# ' "$(by_hand)")"
assert_contains "the file, the check did not finish: the root phase" "slack-update: ${FILE_WORDS} $(by_hand)" "${ERR}"
new_run "printf 'surprise\n' >>\"\${R}/boot/efi/EFI/Slackware/elilo.conf\""
summary_of
file_ok "the file, not understood meanwhile" ""
new_run
printf 'x is not a copy of y; rm -rf z\n' >>"${CONF}"
summary_of
assert_equal "the file, a line like a point: the result" unchecked "$(state_get result_kernel)"
file_ok "the file, a line like a point" ""
FILE_WORDS="These commands are also in"

# A file that cannot be written changes no result.
new_run 'mkdir "$(ls -d "${R}"/var/log/slack-update/run-* | tail -n 1)/kernel-by-hand.txt"'
summary_of
assert_equal "the file cannot be written: the result" "2 failed declined" \
	"${STATUS} $(state_get state) $(state_get result_kernel)"
assert_contains "the file cannot be written: it is said" "slack-update: $(by_hand) could not be written" "${ERR}"
assert_equal "the file cannot be written: no path of it" 0 \
	"$(printf '%s\n' "${OUT}${ERR}" | grep -c -e 'also in' -e 'What to do is in')"
assert_contains "the file cannot be written: the commands are printed" "${CP_KERNEL//@R@/"${R}"}" "${SUMMARY}"
# Nor does one that has no room for all of it.
if [ -e /dev/full ] && [ "${EUID}" -ne 0 ]; then
	new_run 'ln -s /dev/full "$(ls -d "${R}"/var/log/slack-update/run-* | tail -n 1)/kernel-by-hand.txt"'
	summary_of
	assert_contains "no room for the file: it is said" "slack-update: $(by_hand) could not be written" "${ERR}"
	assert_equal "no room for the file: nothing is left" no "$([ -e "$(by_hand)" ] && echo yes || echo no)"
fi

# --- after the tmux session ---

# after_session - what is printed after the session has closed.
after_session() {
	printf '%s\n' "${OUT##*Press Enter to close.}"
}
new_run
summary_of
SAVED="${XDG_STATE_HOME}/slack-update/upgrade-summary.txt"
assert_equal "after the session, declined" \
	"Do not restart the machine yet: the kernel and bootloader check failed. What to do is in $(by_hand)
${AGAIN_USER}
The summary of the run is in ${SAVED}" "$(after_session)"
new_run 'rm "${R}/boot/initrd-7.3.7.img"'
summary_of
SAVED="${XDG_STATE_HOME}/slack-update/upgrade-summary.txt"
assert_equal "after the session, failed" \
	"Do not restart the machine yet: the kernel and bootloader check failed. What to do is in $(by_hand)
${AGAIN_USER}
The summary of the run is in ${SAVED}" "$(after_session)"
unfollowed
summary_of
SAVED="${XDG_STATE_HOME}/slack-update/upgrade-summary.txt"
assert_equal "after the session, unchecked" \
	"Before you restart the machine, check what ELILO boots. What to look at is in $(by_hand)
The summary of the run is in ${SAVED}" "$(after_session)"
new_run 'mkdir "$(ls -d "${R}"/var/log/slack-update/run-* | tail -n 1)/kernel-by-hand.txt"'
summary_of
SAVED="${XDG_STATE_HOME}/slack-update/upgrade-summary.txt"
assert_equal "after the session, no file" \
	"Do not restart the machine yet: the kernel and bootloader check failed.
${AGAIN_USER}
The summary of the run is in ${SAVED}" "$(after_session)"

# --- unchecked, with the files found ---

# found_run [SCRIPT] - a run that follows no package, as this system was not booted
# from the default entry, and whose upgrade copied the new kernel there, as a copy
# and an edit by hand do; SCRIPT is run before the front end.
found_run() {
	new_run 'cp "${R}/boot/vmlinuz-7.3.7" "${R}/boot/efi/EFI/Slackware/vmlinuz"
cp "${R}/boot/initrd-7.3.7.img" "${R}/boot/efi/EFI/Slackware/initrd.gz"'
	printf '%s\n' 'BOOT_IMAGE=dev000:\EFI\Slackware\other root=/dev/sda2' >"${R}/proc/cmdline"
	eval "${1:-}"
	summary_of
	FILE=$(by_hand)
}
FOUND="the default entry of @R@/boot/efi/EFI/Slackware/elilo.conf boots @R@/boot/efi/EFI/Slackware/vmlinuz and @R@/boot/efi/EFI/Slackware/initrd.gz, the same as @R@/boot/vmlinuz-7.3.7 and @R@/boot/initrd-7.3.7.img of the installed kernel 7.3.7 with its modules, but this system was not booted from the default entry"
COMPARED="  slack-update compared the files of the default entry of @R@/boot/efi/EFI/Slackware/elilo.conf with the installed kernel 7.3.7: they are the same, and /lib/modules/7.3.7 is there."
CANNOT_KNOW="  What slack-update cannot know before a restart is that this entry starts this system: ELILO starts its default entry, and its root= (in its append= line, or on a line of its own) must be the root file system of this system."
AFTER_RESTART="After a restart from that entry, slack-update sees that this system was booted from it, and its runs do not say unchecked for this again."
RESTART="  So restart the machine. ${AFTER_RESTART}"
WARNING_FOUND="slack-update confirms the kernel that ELILO boots only after a restart from its default entry"
HEADING_FOUND="What slack-update found about the kernel that ELILO boots:"
SEE="  To see for yourself that the files are the same:"
CMP_FOUND="  cmp @R@/boot/efi/EFI/Slackware/vmlinuz @R@/boot/vmlinuz-7.3.7
  cmp @R@/boot/efi/EFI/Slackware/initrd.gz @R@/boot/initrd-7.3.7.img
    these must print nothing: cmp prints nothing when two files are the same"
NEXT_FOUND="  - restart the machine from the default entry of ELILO: its files are those of the installed kernel 7.3.7, as shown above"
CMP_RULE='The command "cmp FILE1 FILE2"'

found_run
assert_equal "found: a warning" "1 unchecked" "${STATUS} $(state_get result_kernel)"
assert_equal "found: the reason" "${FOUND//@R@/"${R}"}" "$(state_get reason_kernel)"
assert_equal "found: the step" 1 "$(grep -c -E '^  kernel +unchecked \(the default entry of ' <<<"${SUMMARY}")"
assert_contains "found: the step, the point" "unchecked (${FOUND//@R@/"${R}"})" "${SUMMARY}"
assert_contains "found: the summary" "${WARNING_FOUND}:
  - ${FOUND//@R@/"${R}"}
${HEADING_FOUND}
${COMPARED//@R@/"${R}"}" "${SUMMARY}"
assert_equal "found: the reason of the run" "${WARNING_FOUND}" "$(state_get reason)"
assert_equal "found: it does not say that the kernel is not known" 0 \
	"$(printf '%s\n' "${SUMMARY}" "${ERR}" "$(cat "${FILE}")" | grep -c 'does not know the kernel')"
assert_contains "found: the heading of the root phase" "slack-update: ${HEADING_FOUND}
${COMPARED//@R@/"${R}"}" "${ERR}"
# shellcheck disable=SC2001 # sed removes the indent of every line, which no expansion does
assert_contains "found: the heading of the file" "# The kernel check says:
# - ${FOUND//@R@/"${R}"}
# ${HEADING_FOUND}
# $(sed 's/^  //' <<<"${COMPARED//@R@/"${R}"}")" "$(cat "${FILE}")"
assert_equal "found: no heading to check" 0 \
	"$(printf '%s\n' "${SUMMARY}" "${ERR}" "$(cat "${FILE}")" | grep -c -e 'check this' -e 'What to do:')"
assert_equal "found: after the session" \
	"Restart the machine from the default entry of ELILO: its files are those of an installed kernel. What slack-update found is in ${FILE}
The summary of the run is in ${XDG_STATE_HOME}/slack-update/upgrade-summary.txt" "$(after_session)"
advice "found" "${COMPARED}
${CANNOT_KNOW}
${RESTART}
${SEE}
${CMP_FOUND}"
no_cp "found"
for where in summary root file; do
	case "${where}" in
	summary) text=${SUMMARY} ;;
	root) text=${ERR} ;;
	file) text=$(cat "${FILE}") ;;
	esac
	assert_equal "found, ${where}: not the rule, nor what cmp does in general" 0 \
		"$(grep -c -F -e "${MUST}" -e "${CMP_RULE}" -e 'In case' <<<"${text}")"
	assert_equal "found, ${where}: no failure" 0 "$(grep -c -i -e 'do not restart' -e failed <<<"${text}")"
done
assert_contains "found: next" "${NEXT_FOUND}" "${SUMMARY}"
assert_equal "found: next, nothing to check first" 0 \
	"$(grep -c -e 'check what ELILO boots' -e 'after that check' <<<"${SUMMARY%%Press Enter*}")"
file_ok "the file, found" "cmp cmp"
paste_file "the file, found"
text=${COMPARED#  }
assert_contains "the file, found: what was found, as a comment" "# ${text//@R@/"${R}"}" "$(cat "${FILE}")"
assert_contains "the file, found: what to do, as a comment" "# ${RESTART#  }" "$(cat "${FILE}")"
assert_equal "the file, found: every line is a comment or a command" 0 "$(grep -c -v -e '^# ' -e '^[a-z]' "${FILE}")"
assert_equal "the file, found: slack-update is never a command" 0 "$(grep -v '^#' "${FILE}" | grep -c -i 'slack-update')"

# With no initrd: one file, said the short way.
found_run 'sed -i "/initrd=/d" "${CONF}"'
assert_equal "found, no initrd: the reason" \
	"the default entry of ${CONF} boots ${IMAGE} without an initrd, the same as ${KERNEL_NEW} of the installed kernel 7.3.7 with its modules, but this system was not booted from the default entry" \
	"$(state_get reason_kernel)"
advice "found, no initrd" "  slack-update compared the kernel of the default entry of @R@/boot/efi/EFI/Slackware/elilo.conf, which names no initrd, with the installed kernel 7.3.7: it is the same, and /lib/modules/7.3.7 is there.
${CANNOT_KNOW}
${RESTART}
${SEE}
  cmp @R@/boot/efi/EFI/Slackware/vmlinuz @R@/boot/vmlinuz-7.3.7
    these must print nothing: cmp prints nothing when two files are the same"
assert_contains "found, no initrd: the summary" "${WARNING_FOUND}:" "${SUMMARY}"
assert_equal "found, no initrd: the reason of the run" "${WARNING_FOUND}" "$(state_get reason)"
file_ok "the file, found, no initrd" "cmp"
paste_file "the file, found, no initrd"

# The entry boots another installed kernel, and that of Slackware differs: the
# restart is one way, the copy of the kernel of Slackware first the other.
new_run 'cp "${R}/boot/vmlinuz-6.1" "${R}/boot/efi/EFI/Slackware/vmlinuz"
cp "${R}/boot/initrd-6.1.img" "${R}/boot/efi/EFI/Slackware/initrd.gz"'
pkg_add kernel-other-6.1-x86_64-1 boot/vmlinuz-6.1 lib/modules/6.1/
mkdir -p "${R}/lib/modules/6.1"
printf 'kernel 6.1\n' >"${R}/boot/vmlinuz-6.1"
printf 'initrd 6.1\n' >"${R}/boot/initrd-6.1.img"
printf '%s\n' 'BOOT_IMAGE=dev000:\EFI\Slackware\other root=/dev/sda2' >"${R}/proc/cmdline"
summary_of
FILE=$(by_hand)
assert_equal "found, another kernel: the reason" \
	"the default entry of ${CONF} boots ${IMAGE} and ${INITRD}, the same as ${R}/boot/vmlinuz-6.1 and ${R}/boot/initrd-6.1.img of the installed kernel 6.1 with its modules, but this system was not booted from the default entry; ${IMAGE} is not a copy of ${KERNEL_NEW}; ${INITRD} is not a copy of ${INITRD_NEW}" \
	"$(state_get reason_kernel)"
advice "found, another kernel" "  slack-update compared the files of the default entry of @R@/boot/efi/EFI/Slackware/elilo.conf with the installed kernel 6.1: they are the same, and /lib/modules/6.1 is there.
${CANNOT_KNOW}
  ${AFTER_RESTART}
${SEE}
  cmp @R@/boot/efi/EFI/Slackware/vmlinuz @R@/boot/vmlinuz-6.1
  cmp @R@/boot/efi/EFI/Slackware/initrd.gz @R@/boot/initrd-6.1.img" "${CASE}" "${CP_KERNEL}
${CP_INITRD}"
assert_contains "found, another kernel: the summary" "${WARNING_FOUND}:" "${SUMMARY}"
assert_equal "found, another kernel: the reason of the run" "${WARNING_FOUND}" "$(state_get reason)"
assert_equal "found, another kernel: no restart before the case of a copy" 0 \
	"$(printf '%s\n' "${SUMMARY}" "${ERR}" "$(cat "${FILE}")" | grep -c 'So restart the machine')"
assert_contains "found, another kernel: next" \
	"  - restart the machine from the default entry of ELILO, whose files are those of the installed kernel 6.1, or first copy the kernel of Slackware there, as shown above" "${SUMMARY}"
assert_equal "found, another kernel: next, nothing else about it" 0 \
	"$(grep -c -e 'check what ELILO boots' -e 'after that check' -e 'its files are those of the installed kernel 6.1, as shown' <<<"${SUMMARY%%Press Enter*}")"
assert_contains "found, another kernel: after the session" \
	"Before you restart the machine, check what ELILO boots. What to look at is in ${FILE}" "$(after_session)"
file_ok "the file, found, another kernel" "cmp cmp cp cp sync cmp cmp"
paste_file "the file, found, another kernel"
assert_equal "the file, found, another kernel: the files" "kernel 7.3.7 initrd 7.3.7" "$(cat "${IMAGE}") $(cat "${INITRD}")"

# Names that are not plain, without a blank, are quoted, in the point and in the
# commands, which can be pasted.
for name in "it's;\$(touch_x)" "a!b&c|d"; do
	new_run
	odd_names "${name}"
	printf 'slackware64 slackpkg 16.0.1 noarch 1 slackpkg-16.0.1-noarch-1 ./slackware64/ap txz\n' \
		>>"${R}/var/lib/slackpkg/pkglist"
	next_run
	sed -i -e 's/^state=.*/state=failed/' -e '$a result_kernel=failed' "${STATE}"
	sed -i '/^elilo_/d' "${STATE}"
	cp "${KERNEL_NEW}" "${IMAGE}"
	cp "${INITRD_NEW}" "${INITRD}"
	export FAKE_UNAME_R=7.3.7
	summary_of
	export FAKE_UNAME_R=7.3.4
	FILE=$(by_hand)
	printf -v quoted '%q' "${DIR}"
	assert_equal "found, directory '${name}': the reason" \
		"the default entry of ${quoted}/elilo.conf boots ${quoted}/vmlinuz and ${quoted}/initrd.gz, the same as ${KERNEL_NEW} and ${INITRD_NEW} of the installed kernel 7.3.7 with its modules, but this system was not booted from the default entry" \
		"$(state_get reason_kernel)"
	file_ok "the file, found, directory '${name}'" "cmp cmp"
	assert_equal "the file, found, directory '${name}': the commands" \
		"cmp ${quoted}/vmlinuz ${KERNEL_NEW}
cmp ${quoted}/initrd.gz ${INITRD_NEW}" "$(grep -v '^#' "${FILE}")"
	paste_file "the file, found, directory '${name}'"
done

# The point as a run-state of before has it, with no paths: the text of before.
VERDICT=unchecked FILES=""
OUT=$'unchecked\nthis system was not booted from the default entry of '"${CONF}"
ADVICE=$(advice_lines)
assert_contains "the point of before: the rule" "  The default entry of ${CONF} ${MUST}." "${ADVICE}"
assert_contains "the point of before: what cmp does" "  ${CMP_RULE} prints nothing when two files are the same." "${ADVICE}"
assert_equal "the point of before: nothing found" 0 "$(grep -c -e compared -e '^  cmp ' <<<"${ADVICE}")"

# --- what to do first, and what to do before the restart ---


# line_of TEXT LINES - the number of the first line of LINES that has TEXT, else 0.
line_of() {
	local n
	n=$(grep -n -F -m 1 -e "$1" <<<"$2" | cut -d : -f 1)
	printf '%s\n' "${n:-0}"
}

# first_then NAME FIRST THEN LINES - LINES have FIRST, and THEN after it.
first_then() {
	local first then
	first=$(line_of "$2" "$4")
	then=$(line_of "$3" "$4")
	if [ "${first}" -gt 0 ] && [ "${then}" -gt "${first}" ]; then
		pass "$1"
	else
		fail "$1" "'$2' at line ${first}, '$3' at line ${then}"
	fi
}

# Versions in the names: the edit comes first, and what the next run can tell last.
# versioned_run [SCRIPT] - a run whose default entry has versions in its names.
versioned_run() {
	new_run "${1:-}"
	sed -i -e "s/=vmlinuz$/=vmlinuz-7.3.4/" -e "s/=initrd\.gz/=initrd-7.3.4.img/" "${CONF}"
	mv "${IMAGE}" "${DIR}/vmlinuz-7.3.4"
	mv "${INITRD}" "${DIR}/initrd-7.3.4.img"
	sed -i "s/vmlinuz/vmlinuz-7.3.4/" "${R}/proc/cmdline"
	summary_of
	FILE=$(by_hand)
}
versioned_run
EDIT_FIRST="Edit ${CONF} too, after the commands below: in its default entry, replace vmlinuz-7.3.4 with vmlinuz-7.3.7 (image= line) and initrd-7.3.4.img with initrd-7.3.7.img (initrd= line). Copying alone is not enough: the machine would start the old kernel, whose modules are gone."
TELL="If it says ok, the copy and the edit are right, and only the restart is left. If it says failed or unchecked, the copy or the edit is missing: run the cmp commands above again, which must print nothing, and check that the image= and initrd= lines of the default entry of ${CONF} name vmlinuz-7.3.7 and initrd-7.3.7.img."
TELL_USER="${AGAIN}. ${TELL}"
TELL_ROOT="${AGAIN} (with --sudo when you use sudo). ${TELL}"
for where in summary root file; do
	case "${where}" in
	summary) text=${ADVICE} ;;
	root) text=${ERR} ;;
	file) text=$(cat "${FILE}") ;;
	esac
	first_then "versions, ${where}: the edit before the first cp" "${EDIT_FIRST}" "cp ${R}/boot/vmlinuz-7.3.7" "${text}"
	first_then "versions, ${where}: and after the last cmp" "cmp ${R}/boot/initrd-7.3.7.img" "Then edit ${CONF}: " "${text}"
	assert_equal "versions, ${where}: no promise that it checks" 0 "$(grep -c 'it checks the kernel again' <<<"${text}")"
done
assert_equal "versions, summary: the edit is the first thing to do" "  ${EDIT_FIRST}" \
	"$(sed -n '/^To fix it by hand, as root:$/{n;p;q}' <<<"${SUMMARY}")"
assert_equal "versions, file: the edit right after the heading" "# ${EDIT_FIRST}" \
	"$(sed -n '/^# What to do:$/{n;p;q}' "${FILE}")"
assert_contains "versions, summary: then edit, and what the next run can tell" \
	"  Then edit ${CONF}: its default entry must name the new files, vmlinuz-7.3.7 and initrd-7.3.7.img.
${TELL_USER}
These commands are also in ${FILE}" "${SUMMARY}"
assert_contains "versions, root phase: what the next run can tell" "slack-update: ${TELL_ROOT}" "${ERR}"
assert_equal "versions, file: what the next run can tell, last" "# ${TELL_ROOT}" "$(tail -n 1 "${FILE}")"
assert_equal "versions, file: said once" 1 "$(grep -c 'upgrade again' "${FILE}")"
assert_equal "versions, after the session" \
	"${AGAIN}. If it says ok, the copy and the edit are right, and only the restart is left. If it says failed or unchecked, the copy or the edit is missing: check both, as the summary says." \
	"$(after_session | sed -n 2p)"
assert_equal "versions, after the session: no promise that it checks" 0 "$(after_session | grep -c 'it checks the kernel again')"
# Only the kernel is new.
versioned_run 'printf "initrd 7.3.7\n" >"${R}/boot/efi/EFI/Slackware/initrd-7.3.4.img"'
assert_contains "versions, one file: the edit" \
	"  Edit ${CONF} too, after the commands below: in its default entry, replace vmlinuz-7.3.4 with vmlinuz-7.3.7 (image= line). Copying alone" "${ADVICE}"
assert_contains "versions, one file: then edit" "  Then edit ${CONF}: its default entry must name the new file, vmlinuz-7.3.7." "${ADVICE}"
assert_contains "versions, one file: what the next run can tell" \
	"and check that the image= line of the default entry of ${CONF} names vmlinuz-7.3.7." "${SUMMARY}"
# Only the initrd is new: the kernel there is that of 7.3.7 already.
versioned_run 'printf "kernel 7.3.7\n" >"${R}/boot/efi/EFI/Slackware/vmlinuz-7.3.4"'
assert_contains "versions, only the initrd: the edit" \
	"  Edit ${CONF} too, after the commands below: in its default entry, replace initrd-7.3.4.img with initrd-7.3.7.img (initrd= line). Copying alone is not enough: the machine would start with the old initrd, made for a kernel whose modules are gone." \
	"${ADVICE}"
assert_contains "versions, only the initrd: what the next run can tell" \
	"and check that the initrd= line of the default entry of ${CONF} names initrd-7.3.7.img." "${SUMMARY}"

# What the next run says when it was all done (test E2 on the clone), when the edit
# was forgotten, when the copy was, and when only the image= line was edited. The
# names that the advice gave are followed before the restart (D41): ok when it was
# all done, failed when the edit is half done or a file is not there yet (D43).
for edit in yes no copy-no half wrong half-wrong; do
	new_run
	sed -i -e "s/=vmlinuz$/=vmlinuz-7.3.4/" -e "s/=initrd\.gz/=initrd-7.3.4.img/" "${CONF}"
	mv "${IMAGE}" "${DIR}/vmlinuz-7.3.4"
	mv "${INITRD}" "${DIR}/initrd-7.3.4.img"
	sed -i "s/vmlinuz/vmlinuz-7.3.4/" "${R}/proc/cmdline"
	run_with $'y\ny\n'
	FILE=$(by_hand)
	[ "${edit}" = copy-no ] || paste_file "versions, the commands, edit ${edit}"
	case "${edit}" in
	yes | copy-no) sed -i -e "s/-7\.3\.4/-7.3.7/" "${CONF}" ;;
	wrong)
		sed -i -e "s/-7\.3\.4/-7.3.7/" "${CONF}"
		printf 'mine\n' >"${DIR}/initrd-7.3.7.img"
		;;
	half) sed -i -e "s/=vmlinuz-7\.3\.4/=vmlinuz-7.3.7/" "${CONF}" ;;
	half-wrong)
		sed -i -e "s/=vmlinuz-7\.3\.4/=vmlinuz-7.3.7/" "${CONF}"
		printf 'mine\n' >"${DIR}/vmlinuz-7.3.7"
		;;
	esac
	next_run
	run_with $'y\ny\n' --accepted=reboot-pending
	printf '# versions, edit %s: %s; %s\n' "${edit}" "$(result)" "$(state_get reason_kernel)" | sed "s|${R}||g"
	if [ "${edit}" = yes ]; then
		assert_equal "versions, all done: the next run" "1 completed-with-warnings  ok 1" "$(result)"
		assert_equal "versions, all done: the kernel that it boots" \
			"ELILO boots the installed kernel 7.3.7, with its modules and initrd" \
			"$(state_get reason_kernel)"
		assert_equal "versions, all done: the new names followed" \
			"kernel-generic /EFI/Slackware/vmlinuz-7.3.7:/EFI/Slackware/initrd-7.3.7.img" \
			"$(state_get elilo_package) $(state_get elilo_files)"
		# The restart from that entry: then the image is followed, and the next
		# runs say none, or check a new kernel.
		sed -i "s/vmlinuz-7\.3\.4/vmlinuz-7.3.7/" "${R}/proc/cmdline"
		export FAKE_UNAME_R=7.3.7
		next_run
		run_with $'y\n' --accepted=reboot-pending
		assert_equal "versions, all done, after the restart: none" "0 completed  none 0 kernel-generic" \
			"$(result) $(state_get elilo_package)"
		next_run
		program upgrade-all run "R='${R}'; GENERIC=kernel-generic-7.3.7-x86_64-1
$(declare -f pkg_add pkg_remove upgrade_kernel)
upgrade_kernel 7.3.8"
		run_with $'y\ny\n'
		assert_equal "versions, all done, after the restart, a new kernel: checked" "2 failed kernel failed 0" "$(result)"
		assert_contains "versions, all done, after the restart, a new kernel: the point" \
			"${DIR}/vmlinuz-7.3.7 is not a copy of ${R}/boot/vmlinuz-7.3.8" "$(state_get reason_kernel)"
		export FAKE_UNAME_R=7.3.4
	elif [ "${edit}" = no ]; then
		assert_equal "versions, the edit forgotten: the next run" "2 failed kernel failed 0" "$(result)"
	elif [ "${edit}" = wrong ]; then
		# The entry names the new files already: only the copy is left to do.
		FILE=$(by_hand)
		assert_equal "versions, a file copied wrong: the next run" "2 failed kernel failed 0" "$(result)"
		assert_contains "versions, a file copied wrong: the point" \
			"${DIR}/initrd-7.3.7.img is not a copy of ${INITRD_NEW}; slack-update does not copy the files: vmlinuz-7.3.7 has a version in its name" \
			"$(state_get reason_kernel)"
		assert_equal "versions, a file copied wrong: no new names to name" 0 \
			"$(state_get reason_kernel | grep -c 'must name the new ones')"
		assert_contains "versions, a file copied wrong: the copy" \
			"cp ${INITRD_NEW} ${DIR}/initrd-7.3.7.img" "$(cat "${FILE}")"
		assert_equal "versions, a file copied wrong: no edit" 0 \
			"$(grep -c -i 'edit ' "${FILE}")"
	elif [ "${edit}" = half-wrong ]; then
		# The image= line names the new kernel, copied wrong; the initrd= line is old.
		FILE=$(by_hand)
		assert_equal "versions, half, the kernel copied wrong: the next run" "2 failed kernel failed 0" "$(result)"
		assert_contains "versions, half, the kernel copied wrong: only the initrd= line to edit" \
			"# Edit ${CONF} too, after the commands below: in its default entry, replace initrd-7.3.4.img with initrd-7.3.7.img (initrd= line). Copying alone is not enough: the machine would start with the old initrd" \
			"$(cat "${FILE}")"
		assert_equal "versions, half, the kernel copied wrong: no name replaced by itself" 0 \
			"$(grep -c 'replace vmlinuz-7.3.7 with' "${FILE}")"
	elif [ "${edit}" = copy-no ]; then
		# The edit before the copy (D43): the new names are followed though their
		# files are not there yet, and the run after the copy says ok.
		assert_equal "versions, the edit before the copy: the run" "2 failed kernel failed 0" "$(result)"
		assert_equal "versions, the edit before the copy: the new names followed" \
			"kernel-generic /EFI/Slackware/vmlinuz-7.3.7:/EFI/Slackware/initrd-7.3.7.img" \
			"$(state_get elilo_package) $(state_get elilo_files)"
		assert_contains "versions, the copy forgotten: what it says" \
			"${DIR}/vmlinuz-7.3.7 is not there yet: it must be a copy of ${R}/boot/vmlinuz-7.3.7; ${DIR}/initrd-7.3.7.img is not there yet: it must be a copy of ${R}/boot/initrd-7.3.7.img" \
			"$(state_get reason_kernel)"
		# The reason not to copy is the version, which the entry names already.
		assert_contains "versions, the edit before the copy: why no copy" \
			"; slack-update does not copy the files: vmlinuz-7.3.7 has a version in its name" \
			"$(state_get reason_kernel)"
		assert_equal "versions, the edit before the copy: no file of the EFI partition" 0 \
			"$(state_get reason_kernel | grep -c 'not a file of the EFI partition')"
		assert_equal "versions, the edit before the copy: no link or directory" 0 \
			"$(grep -c 'link or a directory' "$(by_hand)")"
		# The entry names the new files already: the copy, and no edit.
		assert_contains "versions, the edit before the copy: the copy" \
			"cp ${R}/boot/vmlinuz-7.3.7 ${DIR}/vmlinuz-7.3.7" "$(cat "$(by_hand)")"
		assert_equal "versions, the edit before the copy: no edit" 0 \
			"$(grep -c -i 'edit ' "$(by_hand)")"
		paste_file "versions, the edit before the copy: the commands of the first run"
		next_run
		run_with $'y\ny\n' --accepted=reboot-pending
		assert_equal "versions, the copy after the edit: the next run" "1 completed-with-warnings  ok 1" "$(result)"
		assert_equal "versions, the copy after the edit: the kernel that it boots" \
			"ELILO boots the installed kernel 7.3.7, with its modules and initrd" \
			"$(state_get reason_kernel)"
	elif [ "${edit}" = half ]; then
		assert_equal "versions, half: the next run" "2 failed kernel failed 0" "$(result)"
		assert_contains "versions, half: the initrd still to copy" \
			"${DIR}/initrd-7.3.4.img is not a copy of ${INITRD_NEW}" "$(state_get reason_kernel)"
	fi
done

unfollowed
sed -i -e "s/=vmlinuz$/=vmlinuz-7.3.4/" "${CONF}"
mv "${IMAGE}" "${DIR}/vmlinuz-7.3.4"
summary_of
assert_equal "versions, unchecked: the edit, after the case it is for" \
	"  In that case, edit ${CONF} too, after the commands below: in its default entry, replace vmlinuz-7.3.4 with vmlinuz-7.3.7 (image= line) and initrd.gz with initrd-7.3.7.img (initrd= line). Copying alone is not enough: ELILO would go on starting what it starts now." \
	"$(sed -n '/^  In case it should follow the kernel of Slackware, copy it there:$/{n;p;q}' <<<"${ADVICE}")"
first_then "versions, unchecked: before the first cp" "In that case, edit" "  cp " "${ADVICE}"
assert_equal "versions, unchecked: nothing about running it again" 0 \
	"$(printf '%s\n' "${OUT}" "${ERR}" "$(cat "$(by_hand)")" | grep -c 'upgrade again')"

# Check again before the restart: declined and failed, everywhere, once, and
# outside what is done as root.
for name in declined failed; do
	if [ "${name}" = declined ]; then
		new_run
	else
		new_run 'rm "${R}/boot/initrd-7.3.7.img"'
	fi
	summary_of
	FILE=$(by_hand)
	assert_equal "again, ${name}: the result" "${name}" "$(state_get result_kernel)"
	assert_equal "again, ${name}: in the summary, after what is done as root" "${AGAIN_USER}" \
		"$(sed -n '/^To fix it by hand, as root:$/,/^These commands are also in/p' <<<"${SUMMARY}" | tail -n 2 | head -n 1)"
	assert_equal "again, ${name}: once in the summary" 1 "$(grep -c 'upgrade again' <<<"${SUMMARY%%Press Enter*}")"
	assert_equal "again, ${name}: nothing to check twice" 0 "$(grep -c -e 'Check the points above' -e 'checks them again' <<<"${SUMMARY}")"
	assert_equal "again, ${name}: in the root phase, after the advice" "slack-update: ${AGAIN_ROOT}" \
		"$(grep -v '^slack-update: These commands' <<<"${ERR}" | tail -n 1)"
	assert_equal "again, ${name}: the last line of the file" "# ${AGAIN_ROOT}" "$(tail -n 1 "${FILE}")"
	assert_contains "again, ${name}: the head of the file" "# ${AGAIN_ROOT}" "$(head -n 7 "${FILE}")"
	assert_contains "again, ${name}: after the session" $'\n'"${AGAIN_USER}"$'\n' "$(after_session)"
	assert_equal "again, ${name}: every line of the file is a comment or a command" 0 "$(grep -c -v -e '^# ' -e '^[a-z]' "${FILE}")"
	assert_equal "again, ${name}: slack-update is never a command of the file" 0 "$(grep -v '^#' "${FILE}" | grep -c -i 'slack-update upgrade')"
done
# Not with unchecked: the next run checks again only after a kernel change.
for script in "" 'pkg_remove kernel-generic-7.3.7-x86_64-1' 'rm "${R}/boot/initrd-7.3.7.img"' \
	'rmdir "${R}/lib/modules/7.3.7"'; do
	unfollowed "${script}"
	summary_of
	assert_equal "again, unchecked '${script}': not said" "unchecked 0" \
		"$(state_get result_kernel) $(printf '%s\n' "${OUT}" "${ERR}" "$(cat "$(by_hand)")" | grep -c 'upgrade again')"
done

# Where no copy can be offered.
CANNOT="Then, before you restart the machine, run slack-update upgrade again, as yourself and not as root"
new_run 'rm "${R}/boot/vmlinuz-7.3.7"'
summary_of
assert_contains "no copy, summary" $'\n'"${CANNOT}: it checks the kernel again and offers the copy."$'\n' "${SUMMARY}"
assert_contains "no copy, root phase" \
	"slack-update: ${CANNOT} (with --sudo when you use sudo): it checks the kernel again and offers the copy." "${ERR}"
assert_equal "no copy, file: once" 1 "$(grep -c 'upgrade again' "$(by_hand)")"

# A check that did not finish: running it again comes first, and once.
SIMPLEST="The simplest is to run slack-update upgrade again, as yourself and not as root (with --sudo when you use sudo): it checks the kernel again and offers the copy when it can be made."
new_run
run_background
kill -TERM -- "-${BG}"
run_end
FILE=$(by_hand)
first_then "did not finish, file: running it again first" "# ${SIMPLEST}" "# The default entry of" "$(cat "${FILE}")"
assert_equal "did not finish, file: said once" 1 "$(grep -c 'upgrade again' "${FILE}")"
first_then "did not finish, root phase: before what is done as root" "slack-update: ${SIMPLEST}" \
	"slack-update: To fix it by hand, as root:" "${ERR}"
assert_equal "did not finish, root phase: said once" 1 "$(grep -c 'upgrade again' <<<"${ERR}")"
# What the summary says of it: the command as the run was started.
VERDICT=failed
OUT=$'failed\nthe kernel check did not finish'
FILES=/EFI/Slackware/vmlinuz:/EFI/Slackware/initrd.gz
first_then "did not finish, the advice: running it again first" "${SIMPLEST}" "  The default entry of" "$(advice_lines)"
ADVICE=$(
	# shellcheck disable=SC1091 # elilo-common.sh is linted on its own
	. "${tests_dir}/../src/elilo-common.sh"
	# shellcheck disable=SC2034 # read by elilo_advice
	ADVICE_UPGRADE="slack-update upgrade --sudo" RS_ELILO_PACKAGE=kernel-generic RS_ELILO_FILES="${FILES}" CY_BOOT="${R}/boot"
	advice_block "" "To fix it by hand, as root:" elilo_advice failed "the kernel check did not finish"
)
first_then "did not finish, with sudo" \
	"The simplest is to run slack-update upgrade --sudo again, as yourself and not as root: it checks the kernel again and offers the copy when it can be made." \
	"To fix it by hand, as root:" "${ADVICE}"
# No point names the file that was read: both names, as either can be it (fact 220).
assert_contains "did not finish, the file not named" \
	"The default entry of elilo.conf (elilo-x86_64.conf when it is alone) must name a kernel" "${ADVICE}"

finish
