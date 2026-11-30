#!/bin/bash
#
#
# Tests for "slack-update check" and "status" with slackpkg+ installed. The answers
# of slackpkg are the captures in slackpkgplus-1.8.4.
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


set -u

tests_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=tests/lib.sh
. "${tests_dir}/lib.sh"
# shellcheck source=tests/update-fixture.sh
. "${tests_dir}/update-fixture.sh"

: "${SLACK_UPDATE:?SLACK_UPDATE must be the path of the built slack-update}"

CAPTURES=${tests_dir}/slackpkgplus-1.8.4
NO_UPDATES="Slackpkg: No updated packages since last check."
UPDATES="Slackpkg: Updated packages are available since last check."
unset SLACKPKGPLUS

# plus_env - a new update fixture on which slackpkg+ is active and its marker is
# in the stored checksum file.
plus_env() {
	update_fixture_new
	export FAKE_NOTIFY_STATUS=0
	export SLACK_UPDATE_FLATPAK="${FIXTURE}/no-such-flatpak"
	PLUS_PLUGIN=${SLACK_UPDATE_ROOT}/usr/libexec/slackpkg/functions.d/slackpkgplus.sh
	PLUS_CONF=${SLACK_UPDATE_ROOT}/etc/slackpkg/slackpkg.conf
	PLUS_LIST=${SLACK_UPDATE_ROOT}/var/lib/slackpkg/pkglist
	PLUS_ASC=${SLACK_UPDATE_ROOT}/var/lib/slackpkg/CHECKSUMS.md5.asc
	mkdir -p "${PLUS_PLUGIN%/*}" "${PLUS_CONF%/*}" "${PLUS_LIST%/*}"
	printf 'WORKDIR=/var/lib/slackpkg\n' >"${PLUS_CONF}"
	printf 'slackware64 bash 5.3.0 x86_64 1 bash-5.3.0-x86_64-1 ./slackware64/a txz\n' >"${PLUS_LIST}"
	printf '#!/bin/sh\n' >"${PLUS_PLUGIN}"
	chmod 755 "${PLUS_PLUGIN}"
	plus_marker marker.asc
}

# plus_off - the plug-in is not there.
plus_off() {
	rm -f "${PLUS_PLUGIN}"
}

# plus_marker FILE - another stored checksum file, one of the captures.
plus_marker() {
	cp "${CAPTURES}/$1" "${PLUS_ASC}"
	chmod u+w "${PLUS_ASC}"
}

# plus_replay NAME - slackpkg answers with the capture.
plus_replay() {
	cp "${CAPTURES}/$1.out" "${FAKE_SLACKPKG_DIR}/check-updates.stdout"
	cp "${CAPTURES}/$1.status" "${FAKE_SLACKPKG_DIR}/check-updates.status"
	: >"${FAKE_SLACKPKG_DIR}/check-updates.stderr"
}

# plus_call - print the SLACKPKGPLUS of the last call of slackpkg as
# SLACKPKGPLUS=VALUE, "unset" when it had none, "no call" without a call.
plus_call() {
	local line
	if [ ! -f "${FAKE_SLACKPKG_DIR}/calls.log" ]; then
		printf 'no call\n'
		return 0
	fi
	line=$(tail -n 1 "${FAKE_SLACKPKG_DIR}/calls.log")
	case "${line}" in
	*SLACKPKGPLUS=*) printf 'SLACKPKGPLUS=%s\n' "${line##*SLACKPKGPLUS=}" ;;
	*) printf 'unset\n' ;;
	esac
}

# log_field N - field N of the last line of check.log.
log_field() {
	tail -n 1 "${XDG_STATE_HOME}/slack-update/check.log" | cut -f"$1"
}

# called_is NAME CALL STATE [EXPORTED] - a check, with SLACKPKGPLUS=EXPORTED in its
# environment when given, calls slackpkg with CALL and ends in STATE.
called_is() {
	rm -f "${FAKE_SLACKPKG_DIR}/calls.log"
	if [ $# -ge 4 ]; then
		SLACKPKGPLUS=$4 run_update check
	else
		run_update check
	fi
	assert_equal "$1: the call" "$2" "$(plus_call)"
	assert_equal "$1: the state" "$3" "$(status_get state)"
}

# refused_is NAME DETAIL TEXT - a check does not call slackpkg and fails with
# update-needed and DETAIL; TEXT is what it and status say.
refused_is() {
	rm -f "${FAKE_SLACKPKG_DIR}/calls.log"
	run_update check
	assert_equal "$1: no call" "no call" "$(plus_call)"
	assert_equal "$1: exit 2" 2 "${STATUS}"
	assert_equal "$1: state" check-failed "$(status_get state)"
	assert_equal "$1: reason" update-needed "$(status_get reason)"
	assert_equal "$1: detail" "$2" "$(status_get detail)"
	assert_equal "$1: the line" "Check failed: $3." "${OUT}"
	assert_equal "$1: the log" "check-failed|update-needed|-|-" \
		"$(tail -n 1 "${XDG_STATE_HOME}/slack-update/check.log" | cut -f2-5 | tr '\t' '|')"
	run_update status
	assert_equal "$1: status exit 2" 2 "${STATUS}"
	assert_contains "$1: status text" "The check did not get an answer: $3." "${OUT}"
	assert_equal "$1: status warns of nothing" "" "${ERR}"
}

NO_LIST="slackpkg cannot answer until the next slackpkg update: there is no package list yet"
OLD_LIST="slackpkg cannot answer until the next slackpkg update: the stored lists are those of slackpkg+, which is removed or turned off"
UNKNOWN_MARKER="slackpkg cannot answer until the next slackpkg update: the stored checksum file is not understood"
OTHER_DIRECTORY="slackpkg cannot answer: WORKDIR in slackpkg.conf is not /var/lib/slackpkg, and slackpkg+ is installed"

# --- Whether and how slackpkg is called ------------------------------------

plus_env
plus_replay s5-none
called_is "active, marker" unset no-new-updates
called_is "active, marker, exported" unset no-new-updates off

plus_env
plus_marker plain.asc
plus_replay s8-marker-missing-off
called_is "active, no marker" SLACKPKGPLUS=off no-new-updates
called_is "active, no marker, exported" SLACKPKGPLUS=off no-new-updates on

plus_env
plus_marker invalid.asc
plus_replay s9-invalid-still-down
called_is "active, marker, repositories down" unset no-new-updates on

plus_env
chmod a-x "${PLUS_PLUGIN}"
plus_marker plain.asc
slackpkg_no_updates
called_is "plug-in not executable" unset no-new-updates
called_is "plug-in not executable, exported" SLACKPKGPLUS=on no-new-updates on

plus_env
plus_off
plus_marker plain.asc
slackpkg_no_updates
called_is "plain" unset no-new-updates
called_is "plain, exported" SLACKPKGPLUS=on no-new-updates on

# A checksum file that does not tell: no call when slackpkg+ is active, as before
# when it is not.
for case in missing empty unreadable; do
	[ "${case}" != unreadable ] || [ "${EUID}" -ne 0 ] || continue
	plus_env
	case "${case}" in
	missing) rm -f "${PLUS_ASC}" ;;
	empty) : >"${PLUS_ASC}" ;;
	unreadable) chmod 000 "${PLUS_ASC}" ;;
	esac
	slackpkg_no_updates
	refused_is "checksum file ${case}, active" unknown-marker "${UNKNOWN_MARKER}"
	plus_off
	called_is "checksum file ${case}, plain" unset no-new-updates
done

# A read error is not "no marker". The fake grep fails as the real one does, on the
# search for the whole line, for the word, or both.
real_grep=$(command -v grep)
plain_path=${PATH}
for case in -aqxF -aqiF both; do
	plus_env
	plus_marker plain.asc
	slackpkg_no_updates
	mkdir "${FIXTURE}/grep-bin"
	cat >"${FIXTURE}/grep-bin/grep" <<EOF
#!/bin/bash
if [ "\${!#}" = "${PLUS_ASC}" ]; then
	case "${case}" in
	both | "\$1")
		printf 'grep: %s: Input/output error\n' "${PLUS_ASC}" >&2
		exit 2
		;;
	esac
fi
exec "${real_grep}" "\$@"
EOF
	chmod 755 "${FIXTURE}/grep-bin/grep"
	PATH=${FIXTURE}/grep-bin:${plain_path}
	refused_is "read error in ${case}, active" unknown-marker "${UNKNOWN_MARKER}"
	plus_off
	called_is "read error in ${case}, plain" unset no-new-updates
	if [ "${case}" = -aqxF ]; then
		printf 'SLACKPKGPLUS_one[MD5] 0\n' >>"${PLUS_ASC}"
		refused_is "read error in ${case}, the word, plain" unknown-marker \
			"${UNKNOWN_MARKER}"
	fi
	PATH=${plain_path}
done

# The word without the whole marker line: no call, active or not.
for line in 'SLACKPKGPLUS_one[MD5] 5128b2cd9736a1d4f24a9333052db791' \
	' slackpkgplus repositories' 'slackpkgplus repositories 2'; do
	plus_env
	plus_marker plain.asc
	printf '%s\n' "${line}" >>"${PLUS_ASC}"
	slackpkg_no_updates
	refused_is "'${line}', active" unknown-marker "${UNKNOWN_MARKER}"
	plus_off
	refused_is "'${line}', plain" unknown-marker "${UNKNOWN_MARKER}"
done

# No package list: no call, active or not.
for case in missing empty directory; do
	plus_env
	rm -f "${PLUS_LIST}"
	[ "${case}" != empty ] || : >"${PLUS_LIST}"
	[ "${case}" != directory ] || mkdir "${PLUS_LIST}"
	slackpkg_updates
	refused_is "list ${case}, active" no-list "${NO_LIST}"
	plus_off
	refused_is "list ${case}, plain" no-list "${NO_LIST}"
done

# Another WORKDIR: no call when active; as before when not, with no look at the
# list and the checksum file of the standard directory.
for conf in 'WORKDIR=/srv/x' 'TEMP=/var/cache/packages' 'WORKDIR=$X/slackpkg' ''; do
	plus_env
	printf '%s\n' "${conf}" >"${PLUS_CONF}"
	slackpkg_no_updates
	refused_is "conf '${conf}', active" other-directory "${OTHER_DIRECTORY}"
	plus_off
	rm -f "${PLUS_LIST}"
	called_is "conf '${conf}', plain" unset no-new-updates
done
plus_env
rm -f "${PLUS_CONF}"
refused_is "no slackpkg.conf, active" other-directory "${OTHER_DIRECTORY}"

# Other ways to write the standard directory.
for conf in 'WORKDIR="/var/lib/slackpkg/" # lists' "WORKDIR='/var/lib/slackpkg'" \
	'export WORKDIR=/var/lib/slackpkg//'; do
	plus_env
	printf '%s\n' "${conf}" >"${PLUS_CONF}"
	plus_replay s5-none
	called_is "conf ${conf}" unset no-new-updates
done

plus_env
SLACK_UPDATE_SLACKPKG=/nonexistent run_update check
assert_equal "no slackpkg comes first" no-slackpkg "$(status_get reason)"

status_seed state=check-failed reason=update-needed detail=x-other failures=1 \
	failing_since=1794484800
run_update status
assert_equal "unknown detail: exit 2" 2 "${STATUS}"
assert_contains "unknown detail: the text" \
	"The check did not get an answer: slackpkg cannot answer." "${OUT}"

# --- Reading the answer ----------------------------------------------------

# answer_is NAME EXIT STATE [REASON [DETAIL]] - the result of a check.
answer_is() {
	run_update check
	assert_equal "$1: exit" "$2" "${STATUS}"
	assert_equal "$1: state" "$3" "$(status_get state)"
	assert_equal "$1: reason" "${4:-}" "$(status_get reason)"
	if [ "${4:-}" = update-needed ]; then
		assert_equal "$1: detail" "$5" "$(status_get detail)"
	fi
}

# The captures, with slackpkg+ active and the marker present.
while read -r name code state reason detail; do
	plus_env
	plus_replay "${name}"
	answer_is "${name}" "${code}" "${state}" "${reason}" "${detail}"
done <<'TABLE'
s5-none 0 no-new-updates
s7-cache 0 no-new-updates
s7-cache-user 0 no-new-updates
s9-invalid-still-down 0 no-new-updates
s5-repo 0 no-new-updates
s6-one404 0 no-new-updates
s6-one-refused 0 no-new-updates
s9-invalid-now-up 0 no-new-updates
s5-slackware 1 updates-available
s5-both 1 updates-available
s6-mirror-404 2 check-failed mirror-unreachable
s6-mirror-refused 2 check-failed mirror-unreachable
s6-mirror-captive 2 check-failed mirror-unreachable
s6-mirror-hang 2 check-failed mirror-unreachable
s6-all-refused 2 check-failed mirror-unreachable
s8-marker-present-off 2 check-failed update-needed old-list
TABLE

plus_env
plus_off
plus_replay s12-removed
answer_is "removed, old list" 2 check-failed update-needed old-list
assert_equal "removed, old list: the line" "Check failed: ${OLD_LIST}." "${OUT}"
plus_replay s5-none
answer_is "removed, old list, no news" 2 check-failed unrecognised
plus_replay s5-repo
answer_is "removed, old list, a table" 2 check-failed unrecognised

plus_env
plus_marker plain.asc
plus_replay s5-none
answer_is "no marker, no news" 0 no-new-updates
slackpkg_updates
answer_is "no marker, news" 1 updates-available
plus_replay s5-repo
answer_is "no marker, a table" 2 check-failed unrecognised

plus_env
slackpkg_answer 1 "" "Another instance of slackpkg is running"
printf '%s\n' "$$" >"${SLACK_UPDATE_LOCK_DIR}/slackpkg.$$"
answer_is "active, slackpkg running" 2 check-failed slackpkg-running
plus_env
plus_replay s6-mirror-404
sed -i 's/Official Slackware Repository FAILS/Something else/' \
	"${FAKE_SLACKPKG_DIR}/check-updates.stdout"
answer_is "another FATAL" 2 check-failed unrecognised
plus_env
plus_replay s6-mirror-404
printf '1\n' >"${FAKE_SLACKPKG_DIR}/check-updates.status"
answer_is "the FATAL text with exit 1" 2 check-failed unrecognised

# Changed copies of the table of a good answer. A sed script is the argument.
name64=$(printf 'n%.0s' $(seq 1 64))
mutated_is() {
	# NAME SED EXIT STATE [REASON]
	plus_env
	plus_replay s5-both
	sed -i "$2" "${FAKE_SLACKPKG_DIR}/check-updates.stdout"
	cmp -s "${CAPTURES}/s5-both.out" "${FAKE_SLACKPKG_DIR}/check-updates.stdout" &&
		fail "$1: the copy is changed" "the sed script changed nothing"
	answer_is "$1" "$3" "$4" "${5:-}"
}
bad() {
	mutated_is "$1" "$2" 2 check-failed unrecognised
}
bad "an unknown status" '/ two /s/Up to date/Maybe/'
bad "a status in another case" '/ two /s/Up to date/up to date/'
bad "no status" '/ two /s/Up to date//'
bad "a third column" '/ two /s/Up to date/Up to date now/'
bad "no slackware row" '/ slackware /d'
bad "two slackware rows" '/ slackware /p'
bad "a repository twice" '/ one /p'
bad "a comma in a name" 's/ one / o,ne /'
bad "two words in a name" 's/ one / o ne /'
bad "a name that starts with a dash" 's/ one / -one /'
bad "a name of 65 characters" "s/ one / ${name64}x /"
bad "a byte that is not ASCII in a name" 's/ one / on\xe9 /'
bad "nothing available" 's/AVAILABLE UPDATES/Up to date/'
bad "a line after the table" '$a\ something else'
bad "a row after a blank line" '$a\    three  Up to date'
bad "a line between the sentence and the table" '/Slackpkg:/a\ something'
bad "two headers" '/Repository/p'
bad "the table before the sentence" '/Slackpkg:/{h;d};$G'
bad "no sentence" '/Slackpkg:/d'
bad "another header" 's/Status/State/'
good() {
	mutated_is "$1" "$2" 1 updates-available
}
good "a name of 64 characters" "s/ one / ${name64} /"
good "other characters in a name" 's/ one / a.b_c+d-1 /'
good "no blank line at the end" '$d'
good "one blank between the columns" 's/ one  */ one /'
good "lines before the sentence" "1a\\ mkdir: cannot create directory"
for code in 0 1 2; do
	plus_env
	plus_replay s5-both
	printf '%s\n' "${code}" >"${FAKE_SLACKPKG_DIR}/check-updates.status"
	answer_is "the table with exit ${code}" 2 check-failed unrecognised
done

# News of a repository does not bring back what 9a does not count.
plus_env
supported_system "${SLACK_UPDATE_ROOT}"
run_state_seed state=cancelled upgrade_pending=1
plus_replay s5-repo
answer_is "repository news, upgrade pending" 0 no-new-updates

# --- The repositories in status, in the status file and in the log ---------

# plus_is NAME PLUS REPOS - what the status file says of the repositories.
plus_is() {
	assert_equal "$1: plus" "$2" "$(status_get plus)"
	assert_equal "$1: plus_repos" "$3" "$(status_get plus_repos)"
}

while read -r name plus repos; do
	plus_env
	plus_replay "${name}"
	run_update check
	plus_is "${name}" "${plus}" "${repos}"
done <<'TABLE'
s5-none none
s9-invalid-still-down none
s5-slackware none
s5-repo changed one
s5-both changed one
s6-one404 changed one
s9-invalid-now-up changed one,two
s6-mirror-404 absent
s8-marker-present-off absent
TABLE

plus_env
plus_marker plain.asc
plus_replay s5-none
run_update check
plus_is "no marker, no news" unknown ""
slackpkg_updates
run_update check
plus_is "no marker, news" unknown ""
plus_replay s5-repo
run_update check
plus_is "no marker, a table" absent ""
plus_off
slackpkg_updates
run_update check
plus_is "plain" absent ""
rm -f "${PLUS_LIST}"
run_update check
plus_is "no call" absent ""
mutated_is "half a table" '/ two /s/Up to date//' 2 check-failed unrecognised
plus_is "half a table" absent ""

# The lines of status, in its three states.
CHANGED_LINE='slackpkg+: changed or not reached since the last `slackpkg update`: one, two'
NONE_LINE='slackpkg+: no change seen in the repositories since the last `slackpkg update`'
UNKNOWN_LINE='slackpkg+: the repositories are not known; the last `slackpkg update` did not use slackpkg+'
update_fixture_new
supported_system "${SLACK_UPDATE_ROOT}"
status_is() {
	# NAME EXPECTED SEED... - the lines of status between the Slackware part and
	# Last check, when the last check ended as seeded.
	local name=$1 expected=$2 state
	shift 2
	for state in "state=no-new-updates" "state=updates-available slackpkg_updates=1" \
		"state=check-failed reason=sbo-failed failures=1 failing_since=1794484000"; do
		# shellcheck disable=SC2086 # several KEY=VALUE arguments
		status_seed ${state} sbo=available sbo_packages=2 "sbo_repo=SBo-git current" "$@"
		run_update status
		assert_equal "${name}, ${state%% *}" "${expected}SBo: 2 updates pending (SBo-git current)" \
			"$(printf '%s\n' "${OUT}" | grep -E '^(slackpkg\+|SBo:)')"
		assert_equal "${name}, ${state%% *}: no warning" "" "${ERR}"
	done
}
status_is "changed" "${CHANGED_LINE}"$'\n' plus=changed plus_repos=one,two
status_is "none" "${NONE_LINE}"$'\n' plus=none plus_repos=
status_is "unknown" "${UNKNOWN_LINE}"$'\n' plus=unknown plus_repos=
status_is "absent" "" plus=absent plus_repos=
status_is "an older file" ""
status_seed plus=changed plus_repos=one,two flatpak=available flatpak_refs=3 \
	state=updates-available slackpkg_updates=1
run_update status
assert_equal "before Flatpak, after Slackware" "Slackware|slackpkg+|Flatpak" \
	"$(printf '%s\n' "${OUT}" | sed -n -e 's/^  There are new ChangeLog.*/Slackware/p' \
		-e 's/^slackpkg+:.*/slackpkg+/p' -e 's/^Flatpak:.*/Flatpak/p' | paste -sd'|')"

# Values that do not fit damage the file.
damaged_is() {
	status_seed "$@"
	run_update status
	assert_equal "damaged: $*" 3 "${STATUS}"
	assert_contains "damaged: $*: says so" damaged "${OUT}"
}
damaged_is plus=other
damaged_is plus=changed plus_repos=
damaged_is plus=changed
damaged_is plus=none plus_repos=one
damaged_is plus_repos=one
damaged_is plus=changed plus_repos=a,,b
damaged_is plus=changed plus_repos=a,
damaged_is plus=changed "plus_repos=a b"

# check.log names the repositories before what it says today.
plus_env
plus_replay s5-repo
run_update check
assert_equal "log: the names" "slackpkg+: one; ${UPDATES}" "$(log_field 5)"
assert_equal "log: six fields" 6 \
	"$(tail -n 1 "${XDG_STATE_HOME}/slack-update/check.log" | awk -F '\t' '{ print NF }')"
plus_replay s5-slackware
run_update check
assert_equal "log: no names" "${UPDATES}" "$(log_field 5)"
rows=""
for i in $(seq 10 39); do
	rows="${rows}    repository-number-${i}  AVAILABLE UPDATES\\n"
done
plus_replay s5-repo
sed -i "s/^    two .*/${rows}/" "${FAKE_SLACKPKG_DIR}/check-updates.stdout"
run_update check
assert_equal "log: cut to 200 characters" 200 "$(log_field 5 | tr -d '\n' | wc -c)"
assert_equal "every name is stored" 31 "$(status_get plus_repos | tr ',' '\n' | wc -l)"

# News of a repository notifies nothing and does not hide Slackware's.
plus_env
plus_replay s5-repo
run_update check
run_update check
assert_equal "repository news: no notification" "" "$(cat "${FAKE_NOTIFY_LOG}")"
assert_equal "repository news: notified" none "$(status_get notified)"
plus_replay s5-both
run_update check
assert_contains "then Slackware news: notified" "Slackware updates available" \
	"$(cat "${FAKE_NOTIFY_LOG}")"
assert_equal "then Slackware news: once" 1 "$(wc -l <"${FAKE_NOTIFY_LOG}")"

# A check without an answer drops the names of the last one.
plus_env
plus_replay s5-repo
run_update check
printf '3\n' >"${FAKE_SLACKPKG_DIR}/check-updates.sleep"
SLACK_UPDATE_TIMEOUT=1 run_update check
assert_equal "then no answer: timeout" timeout "$(status_get reason)"
plus_is "then no answer" absent ""
run_update status
assert_equal "then no answer: no line" 0 "$(printf '%s\n' "${OUT}" | grep -c '^slackpkg+')"

# Another source that fails in the same check keeps them.
plus_env
plus_replay s5-repo
export FAKE_FLATPAK_DIR="${FIXTURE}/flatpak"
export SLACK_UPDATE_FLATPAK="${tests_dir}/fake-flatpak.sh"
mkdir -p "${FAKE_FLATPAK_DIR}"
printf '1\n' >"${FAKE_FLATPAK_DIR}/remote-ls.system.status"
printf '1\n' >"${FAKE_FLATPAK_DIR}/remote-ls.user.status"
run_update check
assert_equal "Flatpak failed: reason" flatpak-failed "$(status_get reason)"
assert_equal "Flatpak failed: the log" \
	"slackpkg+: one; The Flatpak query did not get an answer." "$(log_field 5)"
run_update status
assert_contains "Flatpak failed: the line" \
	'slackpkg+: changed or not reached since the last `slackpkg update`: one' "${OUT}"

finish
