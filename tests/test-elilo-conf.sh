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
	assert_equal "$1" "$2||" "${GOT}|${EC_LINE}|${EC_WHY}"
}

# refused NAME LINE WHY CONTENT - CONTENT is not understood because of LINE,
# for exactly the reason WHY, and nothing of it is left.
refused() {
	printf '%s\n' "$4" >"${CONF}"
	refused_now "$1" "$2" "$3"
}

# refused_now NAME LINE WHY - the same for the file as it is.
refused_now() {
	reading
	assert_equal "$1" "refused $2" "${GOT}"
	assert_equal "$1: why" "$3" "${EC_WHY}"
	assert_equal "$1: no separator of points" "${EC_WHY}" "${EC_WHY//; /}"
	assert_equal "$1: nothing is left" "0 0 0 0 " \
		"${#EC_LABEL[@]} ${#EC_IMAGE[@]} ${#EC_INITRD[@]} ${#EC_ROOT[@]} ${EC_DEFAULT}"
}

V=/EFI/Slackware/vmlinuz
I=/EFI/Slackware/initrd.gz
STOCK="0: vmlinuz,${V},${I},/dev/sda2"
MINIMAL='image=vmlinuz
label=one'
TAB=$'\t'

# The reasons that several refusals have.
CONTROL="a control character, or one that is not ASCII"
QUOTES="the double quotes do not end, or have a # in them"
AFTER="text after the double quotes"
UNQUOTED="a value with a blank, a = or a quote has to be in double quotes"
NAME="a file name with a colon, a semicolon or .. in it"
PART="a file name with a / at its end, or an empty or . part"
REPLACED="% or & in a value, which ELILO replaces"
NO_LABEL="this image has no label"
TWICE="two images have this label"
BYTE_FF="the byte ff, which ELILO takes for the end of the file"
IN_QUOTES="a tab in double quotes"

# long COUNT - COUNT characters.
long() {
	printf '%*s' "$1" "" | tr ' ' x
}

# What is understood: the measured files first.
fresh
reading
assert_equal "the stock file" "${STOCK}" "${GOT}"
assert_equal "the stock file: its name" "${CONF}" "${EC_FILE}"
assert_equal "the stock file: its base name" elilo.conf "${EC_NAME}"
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
understood "a global append with none in an image that is not the default (fact 223)" \
	"0: one,${V},, two,${V},,/dev/sda8" 'append="root=/dev/sda8"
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
root_of "blanks between the words of append" /dev/sdb1 'append="  ro   root=/dev/sdb1  quiet "'
root_of "literal replaces root and append" "" 'root=/dev/sda1
append="root=/dev/sdb1"
literal="root=/dev/sdc1"'
root_of "literal before root and append" "" 'literal="root=/dev/sdc1"
append="root=/dev/sdb1"
root=/dev/sda1'
root_of "literal alone" "" 'literal="root=/dev/sdc1 ro"'
understood "literal in another image" "0: one,${V},,/dev/sda1 two,${V},, three,${V},,/dev/sda3" \
	"${MINIMAL}
root=/dev/sda1
image=vmlinuz
label=two
root=/dev/sda2
literal=quiet
image=vmlinuz
label=three
root=/dev/sda3"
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

# A name that is there and is not a regular file is as it is written.
mkdir -p "${ESP}/EFI/Dir/vmlinuz" "${ESP}/EFI/Dir/Upper"
mkfifo "${ESP}/EFI/Dir/pipe"
understood "a directory and a pipe" "0: one,/efi/dir/VMLINUZ,/EFI/Dir/PIPE," 'image=/efi/dir/VMLINUZ
label=one
initrd=/EFI/Dir/PIPE'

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
refused "an option called a[\$(id)]" 1 "unknown option 'a[\$(id)]'" 'a[$(id)]=1'

# Calls one after the other, and a last line without its end.
understood "a file after one that was not understood" "0: one,${V},," "${MINIMAL}"
printf 'image=vmlinuz\nlabel=x' >"${CONF}"
reading
assert_equal "no newline at the end" "0: x,${V},," "${GOT}"
printf 'image=vmlinuz # \r\033\376\nlabel=x\n# \r\033\303\261\001\003\004\005\177\200\n' >"${CONF}"
reading
assert_equal "any character but NUL and ff in a comment" "0: x,${V},," "${GOT}"

# What is not understood. The files with one thing wrong.
# Line ends of Windows on every line (fact 225); understood and refused add a last
# "\n" to their content.
understood "CRLF throughout (fact 225)" "0: x,${V},," $'image=vmlinuz\r\nlabel=x\r'
understood "CRLF throughout, with comments and a blank line" "0: x,${V},," \
	$'# c\r\n\r\nimage=vmlinuz # c\r\nlabel=x\r'
refused "CRLF but one line" 1 "line ends of Windows (CRLF) on some lines only" $'image=vmlinuz\r\nlabel=x\nroot=/dev/sda2\r'
refused "LF but one line" 2 "line ends of Windows (CRLF) on some lines only" $'image=vmlinuz\nlabel=x\r\nroot=/dev/sda2'
refused "CRLF and a CR inside" 2 "${CONTROL}" $'image=vmlinuz\r\nlabel=x\ry\r'
# Without the last newline.
printf 'image=vmlinuz\r\nlabel=x\r' >"${CONF}"
reading
assert_equal "CRLF throughout, the last line with CR and no newline" "0: x,${V},," "${GOT}"
printf 'image=vmlinuz\r\nlabel=x' >"${CONF}"
reading
assert_equal "CRLF throughout, the last line without CR or newline" "0: x,${V},," "${GOT}"
printf 'image=vmlinuz\r' >"${CONF}"
refused_now "one line with CR and no newline is not CRLF" 1 "line ends of Windows (CRLF) on some lines only"
refused "a blank line that ends as in Windows" 3 "line ends of Windows (CRLF) on some lines only" "${MINIMAL}"$'\n\r'
refused "a control character" 2 "${CONTROL}" $'image=vmlinuz\nlabel=x\033y'
refused "a carriage return inside" 2 "${CONTROL}" $'image=vmlinuz\nlabel=x\ry'
refused "DEL" 2 "${CONTROL}" $'image=vmlinuz\nlabel=x\177y'
refused "a character that bash uses inside" 2 "${CONTROL}" $'image=vmlinuz\nlabel=x\001y'
refused "a letter that is not ASCII" 2 "${CONTROL}" $'image=vmlinuz\nlabel=ma\303\261ana'
refused "a byte that is not UTF-8" 2 "${CONTROL}" $'image=vmlinuz\nlabel=x\376'
refused "the byte ff in an option" 2 "${BYTE_FF}" $'image=vmlinuz\nlabel=x\377'
refused "the byte ff in a comment" 3 "${BYTE_FF}" $'image=vmlinuz\nlabel=x\n# a\377b'
refused "the byte ff alone at the end" 4 "${BYTE_FF}" $'image=vmlinuz\nlabel=x\n\n\377'
printf 'image=vmlinuz\n# \377\n# \000\nlabel=x\n' >"${CONF}"
refused_now "the byte ff before a NUL" 2 "${BYTE_FF}"
printf 'image=vmlinuz\n# \000\n# \377\nlabel=x\n' >"${CONF}"
refused_now "a NUL before the byte ff" 2 "a NUL character"
for char in '\002' '\003' '\004' '\005'; do
	# shellcheck disable=SC2059 # the escape in char must be decoded by printf
	printf "image=vmlinuz\nlabel=a${char}\n" >"${CONF}"
	refused_now "the character ${char}" 2 "${CONTROL}"
done
refused "a byte order mark" 1 "${CONTROL}" $'\357\273\277image=vmlinuz\nlabel=x'
printf 'image=vmlinuz\nlabel=x\n# a\000b\n' >"${CONF}"
refused_now "NUL in a comment" 3 "a NUL character"
printf 'image=vmlinuz\nlab\000el=x\n' >"${CONF}"
refused_now "NUL in an option" 2 "a NUL character"

refused "a backslash in an image that is not the default (fact 204)" 10 "a backslash in a value" 'chooser=simple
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
refused "a backslash in quotes" 3 "a backslash in a value" "${MINIMAL}
append=\"a\\b\""
refused "% in a value" 3 "${REPLACED}" "${MINIMAL}
append=\"root=/dev/%D\""
refused "& in a value" 3 "${REPLACED}" "${MINIMAL}
description=\"a & b\""
refused "a # in quotes" 3 "${QUOTES}" "${MINIMAL}
append=\"a # b\""
refused "an unclosed quote" 3 "${QUOTES}" "${MINIMAL}
append=\"root=/dev/sda2"
refused "a value on two lines" 3 "${QUOTES}" "${MINIMAL}
append=\"root=/dev/sda2
ro\""
refused "a quote inside a value" 3 "${UNQUOTED}" "${MINIMAL}
append=root=\"x\""
refused "text after the closing quote" 3 "${AFTER}" "${MINIMAL}
append=\"x\" y"
refused "text next to the closing quote" 3 "${AFTER}" "${MINIMAL}
append=\"x\"y"
refused "two values in quotes" 3 "${AFTER}" "${MINIMAL}
append=\"x\"\"y\""
refused "a value of two words" 3 "${UNQUOTED}" "${MINIMAL}
append=ro quiet"
refused "= in a value without quotes" 3 "${UNQUOTED}" "${MINIMAL}
root=UUID=ab-cd"
for value in 'append=' 'append=""' 'append = # x' 'append= "" # x'; do
	refused "an empty value: ${value}" 3 "'append' has no value" "${MINIMAL}
${value}"
done
refused "an option that needs a value, alone" 3 "'append' has no value" "${MINIMAL}
append"
refused "image alone" 1 "'image' has no value" 'image'
refused "default alone" 1 "'default' has no value" "default
${MINIMAL}"
refused "read-only with a value" 3 "'read-only' takes no value" "${MINIMAL}
read-only=yes"
refused "prompt with an empty value" 1 "'prompt' takes no value" "prompt=
${MINIMAL}"
refused "a value without an option" 3 "there is no option before the =" "${MINIMAL}
=x"
refused "a number that is not one" 1 "'timeout' takes a number" "timeout=1s
${MINIMAL}"
refused "a negative number" 1 "'delay' takes a number" "delay=-1
${MINIMAL}"
for value in 6 9 10 05 -1 a; do
	refused "verbose=${value}" 1 "'verbose' takes a digit from 0 to 5" "verbose=${value}
${MINIMAL}"
done
for value in 0 1 2 3 4 5; do
	understood "verbose=${value}" "0: one,${V},," "verbose=${value}
${MINIMAL}"
done
refused "a chooser that does not exist" 1 "an unknown chooser" "chooser=other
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
refused "a long unknown option is cut" 3 "unknown option 'abcdefghijklmnopqrst...'" "${MINIMAL}
abcdefghijklmnopqrstuvwxyz=1"
refused "a global option after an image" 3 "'timeout' is not an option of an image" "${MINIMAL}
timeout=1"
for option in label=x 'description=x' 'literal=x' text-mode; do
	refused "an option of an image before one: ${option}" 1 "'${option%%=*}' is before the first image" "${option}
${MINIMAL}"
done
refused "a repeated global option" 2 "'delay' is repeated" "delay=1
delay=1
${MINIMAL}"
refused "a repeated option of an image" 4 "'read-only' is repeated" "${MINIMAL}
read-only
read-only"
refused "a repeated label in one image" 3 "'label' is repeated" "${MINIMAL}
label=two"
refused "a repeated label" 4 "${TWICE}" "${MINIMAL}
image=vmlinuz
label=one"
refused "two labels that differ only in case" 4 "${TWICE}" "${MINIMAL}
image=vmlinuz
label=ONE"
refused "an image without a label" 1 "${NO_LABEL}" 'image=vmlinuz
read-only
image=vmlinuz
label=two'
refused "the last image without a label" 3 "${NO_LABEL}" "${MINIMAL}
image=vmlinuz"
refused "a default that no image has" 2 "no image has exactly the label 'nothere'" "delay=1
default=nothere
${MINIMAL}"
refused "a default in other letters" 1 "no image has exactly the label 'ONE'" "default=ONE
${MINIMAL}"
refused "a long default is cut" 1 "no image has exactly the label 'abcdefghijklmnopqrst...'" "default=abcdefghijklmnopqrstuvwxyz
${MINIMAL}"
refused "a file with no image" "" "it has no image" 'delay=1'
refused "a file with no image and a default" "" "it has no image" 'default=x'
: >"${CONF}"
refused_now "an empty file" "" "it has no image"
understood "a global append, none in the image (fact 223)" "0: one,${V},,/dev/sda2" \
	"append=\"root=/dev/sda2 ro\"
${MINIMAL}"
understood "a global append, the default is the second" \
	"1: one,${V},,/dev/sdb1 two,${V},,/dev/sda2" "default=two
append=\"root=/dev/sda2\"
${MINIMAL}
append=\"root=/dev/sdb1\"
image=vmlinuz
label=two"
understood "a global append without root=, the option root of the image" \
	"0: one,${V},,/dev/sda1" "append=quiet
${MINIMAL}
root=/dev/sda1"
understood "a global append before the option root of the image" \
	"0: one,${V},,/dev/sda2" "append=\"root=/dev/sda2\"
${MINIMAL}
root=/dev/sda1"
understood "a global append and literal" "0: one,${V},," "append=\"root=/dev/sda2\"
${MINIMAL}
literal=quiet"
understood "a global initrd of another name in the image (fact 224)" \
	"0: one,${V},/EFI/Slackware/other.gz," "initrd=initrd.gz
${MINIMAL}
initrd=other.gz"

# name_refused WHY NAME... - each NAME is refused as an image and as an initrd.
name_refused() {
	local why=$1 name
	shift
	for name in "$@"; do
		refused "the image ${name}" 3 "${why}" "${MINIMAL}
image=\"${name}\"
label=two"
		refused "the initrd ${name}" 3 "${why}" "${MINIMAL}
initrd=\"${name}\""
		refused "the global initrd ${name}" 1 "${why}" "initrd=\"${name}\"
${MINIMAL}"
	done
}
name_refused "${NAME}" 'dev000:/vmlinuz' '../vmlinuz' 'a..b' '/EFI/../vmlinuz' .. 'a;b'
name_refused "${PART}" / a/ /EFI/ //vmlinuz /EFI//vmlinuz a//b . ./vmlinuz /EFI/./vmlinuz /EFI/.
name_refused "${IN_QUOTES}" "a${TAB}b" "${TAB}a" "a${TAB}"
name_refused "a backslash in a value" '\a'
name_refused "${REPLACED}" 'a%b' 'a&b'
understood "names with dots" "0: one,/EFI/.hidden/a.b.,," 'image=/EFI/.hidden/a.b.
label=one'
refused "a message that ends in /" 1 "${PART}" "message=a/
${MINIMAL}"
refused "a message with a device" 1 "${NAME}" "message=dev000:/x
${MINIMAL}"
refused "a function key with .." 1 "${NAME}" "f12=../x
${MINIMAL}"
refused "a tab in a label" 2 "${IN_QUOTES}" "image=vmlinuz
label=\"a${TAB}b\""
for option in append literal description root; do
	refused "a tab in the quotes of ${option}" 3 "${IN_QUOTES}" "${MINIMAL}
${option}=\"a${TAB}b\""
done
for option in default append root chooser timeout; do
	refused "a tab in the quotes of the global ${option}" 1 "${IN_QUOTES}" "${option}=\"1${TAB}\"
${MINIMAL}"
done
refused "a blank in the option root" 3 "a blank in the value of 'root'" "${MINIMAL}
root=\"/dev/sda1 root=/dev/sda2\""

# The lengths that ELILO has room for.
# limit OPTION MAX LINE BEFORE AFTER EXPECTED - a value of MAX characters between
# BEFORE and AFTER is read as EXPECTED, and one more makes LINE refused.
limit() {
	understood "$1 of $2 characters" "$6" "$4$(long "$2")$5"
	refused "$1 of $(($2 + 1)) characters" "$3" \
		"the value of '$1' is longer than $2 characters" "$4$(long $(($2 + 1)))$5"
}
ONE="0: one,${V},,"
NL=$'\n'
for option in append literal; do
	limit "${option}" 2047 3 "${MINIMAL}${NL}${option}=" "" "${ONE}"
	limit "${option}" 2047 3 "${MINIMAL}${NL}${option}=\"" "\"" "${ONE}"
done
limit append 2047 1 "append=" "${NL}${MINIMAL}${NL}append=x" "${ONE}"
limit description 511 3 "${MINIMAL}${NL}description=" "" "${ONE}"
limit root 255 3 "${MINIMAL}${NL}root=" "" "${ONE}$(long 255)"
limit root 255 1 "root=" "${NL}${MINIMAL}" "${ONE}"
for option in message f1 f12; do
	limit "${option}" 255 1 "${option}=" "${NL}${MINIMAL}" "${ONE}"
done
limit initrd 255 3 "${MINIMAL}${NL}initrd=" "" "${ONE%,,},/EFI/Slackware/$(long 255),"
limit initrd 255 1 "initrd=" "${NL}${MINIMAL}" "${ONE%,,},/EFI/Slackware/$(long 255),"
limit image 255 1 "image=" "${NL}label=one" "0: one,/EFI/Slackware/$(long 255),,"
limit label 511 2 "image=vmlinuz${NL}label=" "" "0: $(long 511),${V},,"
limit default 511 1 "default=" "${NL}image=vmlinuz${NL}label=$(long 511)" "0: $(long 511),${V},,"
refused "a long chooser" 1 "the value of 'chooser' is longer than 511 characters" \
	"chooser=$(long 512)
${MINIMAL}"
refused "a name of 65000 /" 1 "the value of 'image' is longer than 255 characters" \
	"image=$(long 65000 | tr x /)
label=one"

# No text of the file is a format string or comes with control characters.
printf 'image=vmlinuz\nlabel=x\n%%s%%n=1\n' >"${CONF}"
refused_now "an option with %" 3 "unknown option '%s%n'"
printf '\033[31mx=1\n' >"${CONF}"
refused_now "an option with a control character" 1 "${CONTROL}"
refused "a tab between an option and its value" 2 "unknown option, with a tab in it" "image=vmlinuz
label${TAB}one"

# The size.
{
	printf '%s\n' "${MINIMAL}"
	head -c 70000 /dev/zero | tr '\0' '#'
} >"${CONF}"
refused_now "a file of 70 kB" "" "it is longer than 64 kB"
assert_equal "a file of 70 kB: its name" "${CONF}" "${EC_FILE}"
printf '%s\n' "${MINIMAL}" >"${CONF}"
# shellcheck disable=SC2094 # the size is read before the pipeline appends to the file
head -c $((65536 - $(stat -c %s "${CONF}"))) /dev/zero | tr '\0' '#' >>"${CONF}"
reading
assert_equal "a file of 64 kB" "0: one,${V},," "${GOT}"
printf '#' >>"${CONF}"
refused_now "one byte more" "" "it is longer than 64 kB"

# The file itself.
fresh
if [ "$(id -u)" -ne 0 ]; then
	chmod 000 "${CONF}"
	refused_now "a file that cannot be read" "" "it cannot be read"
	chmod 600 "${CONF}"
fi
rm "${CONF}"
mkdir "${CONF}"
refused_now "a directory" "" "it is not a regular file"
rmdir "${CONF}"
mkfifo "${CONF}"
refused_now "a pipe" "" "it is not a regular file"
rm "${CONF}"
refused_now "no file" "" "there is no elilo.conf"
assert_equal "no file: the name it would have" "${CONF}" "${EC_FILE}"
assert_equal "no file: the base name it would have" elilo.conf "${EC_NAME}"
# ELILO boots with it alone (fact 220); its name in other letters is the same file.
esp_file EFI/Slackware/ELILO-x86_64.conf "${MINIMAL}"
reading
assert_equal "an elilo-x86_64.conf alone (fact 220)" "0: one,${V},,||" "${GOT}|${EC_LINE}|${EC_WHY}"
assert_equal "an elilo-x86_64.conf alone: its name" \
	"${EL_DIR}/ELILO-x86_64.conf" "${EC_FILE}"
assert_equal "an elilo-x86_64.conf alone: its base name" ELILO-x86_64.conf "${EC_NAME}"
printf 'surprise\n' >"${EL_DIR}/ELILO-x86_64.conf"
refused_now "an elilo-x86_64.conf alone that is not understood" 1 "unknown option 'surprise'"
assert_equal "an elilo-x86_64.conf alone that is not understood: its base name" \
	ELILO-x86_64.conf "${EC_NAME}"
elilo_conf_stock
esp_file elilo.conf "${MINIMAL}"
EL_DIR=""
refused_now "no ELILO directory" "" "the ELILO directory is not known"
assert_equal "no ELILO directory: no file" "" "${EC_FILE}"
assert_equal "no ELILO directory: no base name" "" "${EC_NAME}"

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
