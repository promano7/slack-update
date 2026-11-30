#!/bin/bash
#
# Tests of the reading of elilo.conf (src/elilo-common.sh).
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

# fresh - a new fixture, with the cycle configuration read from it and the
# ELILO directory as elilo_find gives it.
fresh() {
	elilo_fixture_new
	cycle_config
	ESP="${R}/boot/efi"
	EL_DIR="${ESP}/EFI/Slackware"
	CONF="${EL_DIR}/elilo.conf"
}

# reading - read the configuration and set GOT to what was read, without the
# path of the EFI partition: "refused" and its line, or the default image and
# the label, image, initrd and root of each.
reading() {
	local i
	if elilo_conf_read; then
		GOT="${EC_DEFAULT}:"
		for i in "${!EC_LABEL[@]}"; do
			GOT+=" ${EC_LABEL[i]},${EC_IMAGE[i]#"${ESP}"},${EC_INITRD[i]#"${ESP}"},${EC_ROOT[i]}"
		done
	else
		GOT="refused ${EC_LINE}"
	fi
}

# understood NAME EXPECTED CONTENT - one assertion on a file that is read.
understood() {
	printf '%s\n' "$3" >"${CONF}"
	reading
	assert_equal "$1" "$2" "${GOT}${EC_WHY:+ (${EC_WHY})}"
}

# refused NAME LINE WHY CONTENT - CONTENT is not understood because of LINE,
# for the reason WHY, and nothing of it is left.
refused() {
	printf '%s\n' "$4" >"${CONF}"
	refused_now "$1" "$2" "$3"
}

# refused_now NAME LINE WHY - the same for the file as it is.
refused_now() {
	reading
	assert_equal "$1" "refused $2" "${GOT}"
	assert_contains "$1: why" "$3" "${EC_WHY}"
	assert_equal "$1: nothing is left" "0 0 0 0 " \
		"${#EC_LABEL[@]} ${#EC_IMAGE[@]} ${#EC_INITRD[@]} ${#EC_ROOT[@]} ${EC_DEFAULT}"
}

V=/EFI/Slackware/vmlinuz
I=/EFI/Slackware/initrd.gz
STOCK="0: vmlinuz,${V},${I},/dev/sda2"
MINIMAL='image=vmlinuz
label=one'
TAB=$'\t'

# What is understood: the measured files first.
fresh
reading
assert_equal "the stock file" "${STOCK}" "${GOT}"
assert_equal "the stock file: its name" "${CONF}" "${EC_FILE}"
assert_equal "the stock file: no line, no reason" "|" "${EC_LINE}|${EC_WHY}"

understood "a global initrd (fact 201)" "${STOCK}" 'chooser=simple
delay=1
timeout=1
initrd=initrd.gz
image=vmlinuz
        label=vmlinuz
        read-only
        append="root=/dev/sda2 vga=normal ro sutest=v1"'
understood "two images, default=first, names from the root (fact 204 with /)" \
	"0: first,${V},${I},/dev/sda2 second,${V},${I},/dev/sda2" 'chooser=simple
delay = 1
timeout=1 # a comment after a value
default=first
image=/EFI/Slackware/vmlinuz
        label=first
        initrd=/EFI/Slackware/initrd.gz
        read-only
        append="root=/dev/sda2 vga=normal ro sutest=v2first"
image=/EFI/Slackware/vmlinuz
        label = second
        initrd=/EFI/Slackware/initrd.gz
        read-only
        append="root=/dev/sda2 vga=normal ro sutest=v2second"'
understood "the append of the image replaces the global one (fact 205)" \
	"${STOCK}" 'chooser=simple
delay=1
timeout=1
append="sutest=v3global"
image=vmlinuz
        label=vmlinuz
        initrd=initrd.gz
        root=/dev/sda2
        read-only
        append="sutest2=v3image"'
esp_file EFI/Slackware/elilo-x86_64.conf 'image=other
label=other'
understood "elilo.conf with an elilo-x86_64.conf next to it (fact 206)" \
	"${STOCK}" 'chooser=simple
delay=1
timeout=1
#
image=vmlinuz
        label=vmlinuz
        initrd=initrd.gz
        read-only
        append="root=/dev/sda2 vga=normal ro sutest=v4plain"'
assert_equal "the same: the file that is read" "${CONF}" "${EC_FILE}"

# The example of the package, textmenu_chooser/elilo-textmenu.conf. None of its
# files exist here.
D=/EFI/Slackware/debian
understood "the example of the package" \
	"0: debian,${D}/linux,${D}/root.bin,/dev/ram sda1,${D}/linux,,/dev/sda1 old,${D}/linux.old,,/dev/sda1 shell,${D}/linux,${D}/root.bin,/dev/ram" \
	'#
# force chooser to textmenu
chooser=textmenu

delay=20
prompt

#
# the files containing the text (with attributes) to display
#
message=textmenu-message.msg

#
# files to load when the corresponding function key is pressed
#
f1=general.msg
f2=params.msg

image=debian/linux
	label=debian
	description="Install Debian GNU/Linux"
	read-only
	initrd=debian/root.bin
	root=/dev/ram

image=debian/linux
	label=sda1
	description="Boot Debian Linux, root on sda1"
	read-only
	root=/dev/sda1

image=debian/linux.old
	label=old
	description="Boot Debian Linux, old kernel"
	read-only
	root=/dev/sda1

image=debian/linux
	label=shell
	description="Execute a shell"
	read-only
	initrd=debian/root.bin
	root=/dev/ram
	append="init=/bin/sh"'
fresh
understood "only an image and its label" "0: one,${V},," "${MINIMAL}"
understood "the default is the second image" "1: one,${V},, two,${V},," "default=two
${MINIMAL}
image=vmlinuz
label=two"
understood "no default: the first image" "0: one,${V},, two,${V},," "${MINIMAL}
image=vmlinuz
label=two"
understood "blanks and tabs around everything" "0: one,${V},${I}," \
	"  ${TAB}delay${TAB}=  1 ${TAB}
${TAB}
prompt  # a comment
   # another
image =vmlinuz
label= one${TAB}
initrd${TAB}= \"initrd.gz\"  # a comment"
understood "quotes and a comment at once" "0: one,${V},," 'image="vmlinuz"#x
label="one"# "y'
understood "every option" "0: one,${V},${I}," 'default=one
timeout=10
delay=0
prompt
verbose=5
root=/dev/sda9
read-only
append="root=/dev/sda8"
initrd=initrd.gz
chooser=textmenu
message=m
f1=a
f2=a
f3=a
f4=a
f5=a
f6=a
f7=a
f8=a
f9=a
f10=a
f11=a
f12=a
debug
noedd30
checkalt
image=vmlinuz
label=one
read-only
append="quiet"
literal="quiet"
initrd=initrd.gz
description="The first; a:b .."
text-mode'
understood "a global root and a global append give no root" "0: one,${V},," 'root=/dev/sda9
append="root=/dev/sda8"
image=vmlinuz
label=one
append="quiet"'
understood "a global append with none in an image that is not the default" \
	"0: one,${V},, two,${V},,/dev/sda3" 'append="root=/dev/sda8"
image=vmlinuz
label=one
append=quiet
image=vmlinuz
label=two
root=/dev/sda3'
understood "a global initrd of another name in an image that is not the default" \
	"0: one,${V},${I}, two,${V},/EFI/Slackware/other.gz," 'initrd=initrd.gz
image=vmlinuz
label=one
image=vmlinuz
label=two
initrd=other.gz'
understood "the global initrd written in another way" "0: one,${V},${I}," \
	'initrd=initrd.gz
image=vmlinuz
label=one
initrd=/efi/slackware/INITRD.GZ'
understood "the global initrd written in another way, which does not exist" \
	"0: one,${V},/EFI/Slackware/No.gz," 'initrd=no.gz
image=vmlinuz
label=one
initrd=No.gz'

# root=
root_of() {
	understood "$1" "0: one,${V},,$2" "${MINIMAL}
$3"
}
root_of "root= in append" /dev/sda2 'append="root=/dev/sda2 vga=normal ro"'
root_of "root= by UUID" UUID=ab-cd 'append="ro root=UUID=ab-cd"'
root_of "the last root= of append" /dev/sdb1 'append="root=/dev/sda1 ro root=/dev/sdb1"'
root_of "append before the option root" /dev/sdb1 'append="root=/dev/sdb1"
root=/dev/sda1'
root_of "the option root, append without one" /dev/sda1 'root=/dev/sda1
append="rootfstype=ext4 xroot=/dev/sdc1 noroot rootdelay=5 ROOT=/dev/sdd1"'
root_of "the option root in quotes" UUID=ab-cd 'root="UUID=ab-cd"'
root_of "an empty root= at the end" "" 'append="root=/dev/sdb1 root="
root=/dev/sda1'
root_of "tabs between the words of append" /dev/sdb1 "append=\"ro${TAB}root=/dev/sdb1${TAB}quiet\""
root_of "words of append that a shell would change" /dev/sdb1 \
	'append="* $(touch x) `id` ~ -n root=/dev/sdb1 ;"'
root_of "no root=" "" read-only

# Names on the disk.
fresh
mv "${CONF}" "${EL_DIR}/ELILO.CONF"
mv "${EL_DIR}/vmlinuz" "${EL_DIR}/VMLINUZ"
mv "${EL_DIR}/initrd.gz" "${EL_DIR}/Initrd.GZ"
reading
assert_equal "upper case on the disk" \
	"0: vmlinuz,/EFI/Slackware/VMLINUZ,/EFI/Slackware/Initrd.GZ,/dev/sda2" "${GOT}"
assert_equal "upper case on the disk: the file" "${EL_DIR}/ELILO.CONF" "${EC_FILE}"
fresh
understood "upper case in the file, a file that does not exist as written" \
	"0: one,${V},/EFI/None/No.IMG," 'image=/efi/SLACKWARE/VmLinuz
label=one
initrd=/EFI/None/No.IMG'
assert_equal "the names have the prefix" "${ESP}${V} ${ESP}/EFI/None/No.IMG" \
	"${EC_IMAGE[0]} ${EC_INITRD[0]}"
esp_file vmlinuz 'another kernel'
understood "a name from the root and one from the directory" \
	"0: one,/vmlinuz,, two,${V},," 'image=/vmlinuz
label=one
image=vmlinuz
label=two'

# Names that a shell would take for something else are data.
fresh
for name in '*' '$(touch x)' '-n' '~' '`id`' '[ab]*' "it's" '!x' 'a b' '@' ']' 'a]b' 'x[$(id)]'; do
	understood "the name ${name}" "0: ${name},/EFI/Slackware/${name},," "default=\"${name}\"
image=\"${name}\"
label=\"${name}\""
done
refused "an option called *" 1 "unknown option '*'" '*=1'
refused 'an option called $(id)' 1 "unknown option '\$(id)'" '$(id)=1'
refused "an option called -n" 1 "unknown option '-n'" '-n'
refused "an option called a[\$(id)]" 1 "unknown option" 'a[$(id)]=1'

# Calls one after the other, and a last line without its end.
understood "a file after one that was not understood" "0: one,${V},," "${MINIMAL}"
printf 'image=vmlinuz\nlabel=x' >"${CONF}"
reading
assert_equal "no newline at the end" "0: x,${V},," "${GOT}"
printf 'image=vmlinuz # \r\033\377\nlabel=x\n# \r\033\303\261\001\177\n' >"${CONF}"
reading
assert_equal "any character but NUL in a comment" "0: x,${V},," "${GOT}"

# What is not understood. The files with one thing wrong.
refused "a line that ends as in Windows" 1 "Windows" $'image=vmlinuz\r\nlabel=x\r'
refused "a blank line that ends as in Windows" 3 "Windows" "${MINIMAL}"$'\n\r'
refused "a control character" 2 "control" $'image=vmlinuz\nlabel=x\033y'
refused "a carriage return inside" 2 "control" $'image=vmlinuz\nlabel=x\ry'
refused "DEL" 2 "control" $'image=vmlinuz\nlabel=x\177y'
refused "a character that bash uses inside" 2 "control" $'image=vmlinuz\nlabel=x\001y'
refused "a letter that is not ASCII" 2 "control" $'image=vmlinuz\nlabel=ma\303\261ana'
refused "a byte that is not UTF-8" 2 "control" $'image=vmlinuz\nlabel=x\377'
refused "a byte order mark" 1 "control" $'\357\273\277image=vmlinuz\nlabel=x'
printf 'image=vmlinuz\nlabel=x\n# a\000b\n' >"${CONF}"
refused_now "NUL in a comment" 3 "NUL"
printf 'image=vmlinuz\nlab\000el=x\n' >"${CONF}"
refused_now "NUL in an option" 2 "NUL"

refused "a backslash in an image that is not the default (fact 204)" 10 'backslash' 'chooser=simple
delay = 1
timeout=1 # a comment after a value
default=first
image=/EFI/Slackware/vmlinuz
        label=first
        initrd=/EFI/Slackware/initrd.gz
        read-only
        append="root=/dev/sda2 vga=normal ro sutest=v2first"
image=\EFI\Slackware\vmlinuz
        label = second
        initrd=\EFI\Slackware\initrd.gz
        read-only
        append="root=/dev/sda2 vga=normal ro sutest=v2second"'
refused "a backslash in quotes" 3 'backslash' "${MINIMAL}
append=\"a\\b\""
refused "% in a value" 3 '%' "${MINIMAL}
append=\"root=/dev/%D\""
refused "& in a value" 3 '&' "${MINIMAL}
description=\"a & b\""
refused "a # in quotes" 3 "quotes" "${MINIMAL}
append=\"a # b\""
refused "an unclosed quote" 3 "quotes" "${MINIMAL}
append=\"root=/dev/sda2"
refused "a value on two lines" 3 "quotes" "${MINIMAL}
append=\"root=/dev/sda2
ro\""
refused "a quote inside a value" 3 "quotes" "${MINIMAL}
append=root=\"x\""
refused "text after the closing quote" 3 "quotes" "${MINIMAL}
append=\"x\" y"
refused "text next to the closing quote" 3 "quotes" "${MINIMAL}
append=\"x\"y"
refused "two values in quotes" 3 "quotes" "${MINIMAL}
append=\"x\"\"y\""
refused "a value of two words" 3 "quotes" "${MINIMAL}
append=ro quiet"
refused "= in a value without quotes" 3 "quotes" "${MINIMAL}
root=UUID=ab-cd"
for value in 'append=' 'append=""' 'append = # x' 'append= "" # x'; do
	refused "an empty value: ${value}" 3 "no value" "${MINIMAL}
${value}"
done
refused "an option that needs a value, alone" 3 "no value" "${MINIMAL}
append"
refused "image alone" 1 "no value" 'image'
refused "default alone" 1 "no value" "default
${MINIMAL}"
refused "read-only with a value" 3 "takes no value" "${MINIMAL}
read-only=yes"
refused "prompt with an empty value" 1 "takes no value" "prompt=
${MINIMAL}"
refused "a value without an option" 3 "no option" "${MINIMAL}
=x"
refused "a number that is not one" 1 "number" "timeout=1s
${MINIMAL}"
refused "a negative number" 1 "number" "delay=-1
${MINIMAL}"
refused "a chooser that does not exist" 1 "chooser" "chooser=other
${MINIMAL}"

refused "an unknown option" 3 "unknown option 'foo'" "${MINIMAL}
foo=1"
refused "vmm=" 3 "unknown option 'vmm'" "${MINIMAL}
vmm=xen.gz"
refused "an option in upper case" 3 "unknown option 'APPEND'" "${MINIMAL}
APPEND=quiet"
refused "f13" 1 "unknown option 'f13'" "f13=a
${MINIMAL}"
refused "f0" 1 "unknown option 'f0'" "f0=a
${MINIMAL}"
refused "a long unknown option is cut" 3 "'abcdefghijklmnopqrst...'" "${MINIMAL}
abcdefghijklmnopqrstuvwxyz=1"
refused "a global option after an image" 3 "'timeout'" "${MINIMAL}
timeout=1"
for option in label=x 'description=x' 'literal=x' text-mode; do
	refused "an option of an image before one: ${option}" 1 "'${option%%=*}'" "${option}
${MINIMAL}"
done
refused "a repeated global option" 2 "repeated" "delay=1
delay=1
${MINIMAL}"
refused "a repeated option of an image" 4 "repeated" "${MINIMAL}
read-only
read-only"
refused "a repeated label in one image" 3 "repeated" "${MINIMAL}
label=two"
refused "a repeated label" 4 "label" "${MINIMAL}
image=vmlinuz
label=one"
refused "two labels that differ only in case" 4 "label" "${MINIMAL}
image=vmlinuz
label=ONE"
refused "an image without a label" 1 "label" 'image=vmlinuz
read-only
image=vmlinuz
label=two'
refused "the last image without a label" 3 "label" "${MINIMAL}
image=vmlinuz"
refused "a default that no image has" 2 "'nothere'" "delay=1
default=nothere
${MINIMAL}"
refused "a default in other letters" 1 "'ONE'" "default=ONE
${MINIMAL}"
refused "a long default is cut" 1 "'abcdefghijklmnopqrst...'" "default=abcdefghijklmnopqrstuvwxyz
${MINIMAL}"
refused "a file with no image" "" "no image" 'delay=1'
refused "a file with no image and a default" "" "no image" 'default=x'
: >"${CONF}"
refused_now "an empty file" "" "no image"
refused "a global append with none in the default image" 2 "append" "delay=1
append=quiet
${MINIMAL}"
refused "the same when the default is the second" 2 "append" "default=two
append=quiet
${MINIMAL}
append=quiet
image=vmlinuz
label=two"
refused "a global initrd of another name in the default image" 4 "initrd" "initrd=initrd.gz
${MINIMAL}
initrd=other.gz"
mkdir -p "${ESP}/EFI/Other"
refused "the same name in another directory" 4 "initrd" "initrd=initrd.gz
${MINIMAL}
initrd=/EFI/Other/initrd.gz"

for name in 'dev000:/vmlinuz' '../vmlinuz' 'a..b' '/EFI/../vmlinuz' 'a;b' "a${TAB}b" '\a' 'a%b' 'a&b'; do
	refused "the image ${name}" 3 "" "${MINIMAL}
image=\"${name}\"
label=two"
	refused "the initrd ${name}" 3 "" "${MINIMAL}
initrd=\"${name}\""
	refused "the global initrd ${name}" 1 "" "initrd=\"${name}\"
${MINIMAL}"
done
refused "a message with a device" 1 "file name" "message=dev000:/x
${MINIMAL}"
refused "a function key with .." 1 "file name" "f12=../x
${MINIMAL}"
refused "a tab in a label" 2 "tab" "image=vmlinuz
label=\"a${TAB}b\""
refused "a blank in the option root" 3 "root" "${MINIMAL}
root=\"/dev/sda1 root=/dev/sda2\""

# No text of the file is a format string or comes with control characters.
printf 'image=vmlinuz\nlabel=x\n%%s%%n=1\n' >"${CONF}"
refused_now "an option with %" 3 "unknown option '%s%n'"
printf '\033[31mx=1\n' >"${CONF}"
refused_now "an option with a control character" 1 "control"
assert_equal "the reason is only text" "a control character, or one that is not ASCII" "${EC_WHY}"
refused "a tab between an option and its value" 2 "unknown option" "image=vmlinuz
label${TAB}one"
assert_equal "the reason has no tab" "unknown option, with a tab in it" "${EC_WHY}"

# The size.
{
	printf '%s\n' "${MINIMAL}"
	head -c 70000 /dev/zero | tr '\0' '#'
} >"${CONF}"
refused_now "a file of 70 kB" "" "64 kB"
assert_equal "a file of 70 kB: its name" "${CONF}" "${EC_FILE}"
printf '%s\n' "${MINIMAL}" >"${CONF}"
head -c $((65536 - $(stat -c %s "${CONF}"))) /dev/zero | tr '\0' '#' >>"${CONF}"
reading
assert_equal "a file of 64 kB" "0: one,${V},," "${GOT}"
printf '#' >>"${CONF}"
refused_now "one byte more" "" "64 kB"

# The file itself.
fresh
if [ "$(id -u)" -ne 0 ]; then
	chmod 000 "${CONF}"
	refused_now "a file that cannot be read" "" "cannot be read"
	chmod 600 "${CONF}"
fi
rm "${CONF}"
mkdir "${CONF}"
refused_now "a directory" "" "not a regular file"
rmdir "${CONF}"
mkfifo "${CONF}"
refused_now "a pipe" "" "not a regular file"
rm "${CONF}"
refused_now "no file" "" "elilo.conf"
assert_equal "no file: the name it would have" "${CONF}" "${EC_FILE}"
esp_file EFI/Slackware/ELILO-x86_64.conf 'image=vmlinuz
label=one'
refused_now "an elilo-x86_64.conf alone" "" "elilo.conf"
assert_equal "an elilo-x86_64.conf alone: its name" \
	"${EL_DIR}/ELILO-x86_64.conf" "${EC_FILE}"
elilo_conf_stock
esp_file elilo.conf "${MINIMAL}"
EL_DIR=""
refused_now "no ELILO directory" "" "directory"
assert_equal "no ELILO directory: no file" "" "${EC_FILE}"

# The locale of the user changes nothing.
for locale in C en_US.UTF-8 tr_TR.UTF-8; do
	fresh
	printf 'image=VMLINUZ\nlabel=I\nimage=vmlinuz\nlabel=x\377\n' >"${CONF}"
	GOT=$(LC_ALL=${locale} bash -c '
		. "$1/src/cycle-common.sh"
		. "$1/src/elilo-common.sh"
		cycle_config
		EL_DIR=$2
		elilo_conf_read || printf "%s " "${EC_LINE}"
		printf "image=VMLINUZ\nlabel=I\nimage=vmlinuz\nlabel=i\n" >"$2/elilo.conf"
		elilo_conf_read || printf "%s " "${EC_LINE}"
		printf "image=VMLINUZ\nlabel=I\n" >"$2/elilo.conf"
		elilo_conf_read && printf "%s" "${EC_IMAGE[0]}"
	' bash "${tests_dir}/.." "${EL_DIR}" 2>/dev/null)
	assert_equal "in the locale ${locale}" "4 4 ${EL_DIR}/vmlinuz" "${GOT}"
done

finish
