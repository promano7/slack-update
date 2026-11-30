#!/bin/bash
#
# Tests of the pre-flight checks, through the hidden test commands
# --preflight and --ask of the root phase.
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
# shellcheck source=src/cycle-common.sh
. "${tests_dir}/../src/cycle-common.sh"
# shellcheck source=src/elilo-common.sh
. "${tests_dir}/../src/elilo-common.sh"

: "${SLACK_UPDATE_ROOT_PHASE_BUILT:?SLACK_UPDATE_ROOT_PHASE_BUILT must be the built slack-update-root}"

# The tests set the session variables themselves.

TAB=$'\t'
holder=""

hold_lock() {
	(
		exec 8>>"${R}/var/lib/slack-update/run.lock"
		/usr/bin/flock -x 8
		exec sleep 30
	) &
	holder=$!
	sleep 0.3
}

release_lock() {
	if [ -n "${holder}" ]; then
		kill "${holder}" 2>/dev/null
		wait "${holder}" 2>/dev/null
		holder=""
	fi
}
trap release_lock EXIT

# pf MODE - run the pre-flight in the root phase; sets OUT and STATUS.
pf() {
	run_root --preflight "$1"
}

# has LEVEL CODE - succeed when OUT has a finding of that level and code.
has() {
	case "${TAB}${OUT}" in
	*"${TAB}$1${TAB}$2${TAB}"* | *"
$1${TAB}$2${TAB}"*) return 0 ;;
	esac
	case "${OUT}" in
	"$1${TAB}$2${TAB}"*) return 0 ;;
	esac
	return 1
}

# expect NAME LEVEL CODE - assert the finding is there.
expect() {
	if has "$2" "$3"; then pass "$1"; else fail "$1" "no $2 $3 in '${OUT}'"; fi
}

# expect_none NAME CODE - assert no finding with that code.
expect_none() {
	local line found=""
	while IFS= read -r line; do
		case "${line}" in
		*"${TAB}$2${TAB}"*) found=${line} ;;
		esac
	done <<<"${OUT}"
	if [ -z "${found}" ]; then pass "$1"; else fail "$1" "unexpected '${found}'"; fi
}

# finding CODE - print the message of the finding.
finding() {
	local line
	while IFS= read -r line; do
		case "${line}" in
		*"${TAB}$1${TAB}"*) printf '%s\n' "${line#*"${TAB}$1${TAB}"}" ;;
		esac
	done <<<"${OUT}"
}

# A block code: a changed fixture gives "block CODE" and a non-zero status.
expect_block() {
	expect "$1" block "$2"
	if [ "${STATUS}" -ne 0 ]; then pass "$1 returns non-zero"; else fail "$1 returns non-zero" "status ${STATUS}"; fi
}

# A warn code: "warn CODE" and status 0.
expect_warn() {
	expect "$1" warn "$2"
	assert_equal "$1 returns 0" 0 "${STATUS}"
}

# --- the baseline: the fake root passes every check ---
cycle_fixture_new
pf root
assert_equal "root mode: nothing found" "" "${OUT}"
assert_equal "root mode: returns 0" 0 "${STATUS}"
pf user
assert_equal "user mode: nothing found" "" "${OUT}"
assert_equal "user mode: returns 0" 0 "${STATUS}"

# --- root-user ---
# The root phase refuses to run with SLACK_UPDATE_* set as root, so these
# call the function in this shell.
cycle_config
OUT=$(SLACK_UPDATE_EUID=0 cycle_preflight user)
STATUS=$?
expect_block "effective user 0 in user mode" root-user
OUT=$(SLACK_UPDATE_EUID=0 cycle_preflight root)
expect_none "effective user 0 in root mode has no root-user" root-user
OUT=$(SLACK_UPDATE_EUID=1000 cycle_preflight user)
expect_none "ordinary effective user has no root-user" root-user

# --- gate ---
cycle_fixture_new
printf 'VERSION_ID=15.0\nVERSION_CODENAME=stable\n' >"${R}/etc/os-release"
pf root
expect_block "gate: installed release is not current" gate
cycle_fixture_new
: >"${R}/etc/lilo.conf"
pf root
expect_block "gate: a second bootloader" gate

# --- run-lock ---
cycle_fixture_new
hold_lock
pf user
expect_block "user mode: run lock held" run-lock
pf root
expect_none "root mode does not test the run lock" run-lock
release_lock

# --- slackpkg-lock ---
cycle_fixture_new
: >"${SLACK_UPDATE_LOCK_DIR}/slackpkg.99999"
pf root
expect_block "slackpkg lock, process not running" slackpkg-lock
pf user
expect_block "slackpkg lock in user mode" slackpkg-lock

# --- mirror-count ---
cycle_fixture_new
: >"${R}/etc/slackpkg/mirrors"
pf root
expect_block "no mirror" mirror-count
cycle_fixture_new
printf 'https://a.example/slackware64-current/\nhttps://b.example/slackware64-current/\n' \
	>"${R}/etc/slackpkg/mirrors"
pf root
expect_block "two mirrors" mirror-count

# --- release-mismatch ---
cycle_fixture_new
printf 'https://a.example/slackware64-16.0/\n' >"${R}/etc/slackpkg/mirrors"
pf root
expect_block "mirror 16.0, installed current" release-mismatch
cycle_fixture_new
pf root
expect_none "agreeing releases have no mismatch" release-mismatch
expect_none "one mirror has no mirror-count" mirror-count

# --- release-changed ---
cycle_fixture_new
printf 'format=1\nstate=completed\nlast_release_installed=16.0\nlast_release_mirror=16.0\n' \
	>"${R}/var/lib/slack-update/run-state"
pf root
expect_warn "releases changed since the last completed run" release-changed
assert_contains "the message shows the old and new installed release" \
	"installed 16.0 -> current" "$(finding release-changed)"
printf 'format=1\nstate=completed\nlast_release_installed=current\nlast_release_mirror=current\n' \
	>"${R}/var/lib/slack-update/run-state"
pf root
expect_none "same releases as the last run" release-changed
printf 'format=1\nstate=completed\n' >"${R}/var/lib/slack-update/run-state"
pf root
expect_none "no recorded releases, no warning" release-changed
cycle_fixture_new
printf 'format=1\nstate=completed\nlast_release_installed=16.0\nlast_release_mirror=16.0\n' \
	>"${R}/var/lib/slack-update/run-state"
printf 'https://a.example/slackware64-16.0/\n' >"${R}/etc/slackpkg/mirrors"
pf root
expect_none "releases that disagree give no release-changed" release-changed

# --- conf-outdated ---
cycle_fixture_new
sed -i 's/^# v16.0$/# v15.0/' "${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_block "version comment older than slackpkg" conf-outdated
cycle_fixture_new
printf 'SLACKCFVERSION=15.0\n' >>"${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_block "SLACKCFVERSION older than slackpkg" conf-outdated
cycle_fixture_new
printf 'SLACKCFVERSION=16.0\n' >>"${R}/etc/slackpkg/slackpkg.conf"
sed -i 's/^# v16.0$/# v15.0/' "${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_none "SLACKCFVERSION wins over the comment" conf-outdated
cycle_fixture_new
sed -i 's/^# v16.0$/# v16/' "${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_none "a shorter version is a prefix" conf-outdated
cycle_fixture_new
sed -i '/^# v16.0$/d' "${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_block "no SLACKCFVERSION and no version comment" conf-outdated
assert_contains "the message says the version is not found" "no version" "$(finding conf-outdated)"
cycle_fixture_new
printf 'SLACKCFVERSION=\n' >>"${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_none "an empty SLACKCFVERSION falls back to the comment" conf-outdated

# --- batch ---
cycle_fixture_new
sed -i 's/^BATCH=off$/BATCH=on/' "${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_block "BATCH=on" batch
cycle_fixture_new
sed -i 's/^DEFAULT_ANSWER=n$/DEFAULT_ANSWER=y/' "${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_block "DEFAULT_ANSWER=y" batch
cycle_fixture_new
printf 'BATCH="on"\n' >>"${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_block "a quoted last assignment wins" batch
printf 'BATCH=off\n' >>"${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_none "a later assignment wins" batch

# slackpkg sources the file: comments and "export" are understood.
cycle_fixture_new
sed -i 's/^BATCH=off$/BATCH=on # unattended/' "${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_block "BATCH=on with a comment" batch
cycle_fixture_new
sed -i 's/^DEFAULT_ANSWER=n$/DEFAULT_ANSWER="y" # c/' "${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_block "DEFAULT_ANSWER quoted with a comment" batch
cycle_fixture_new
sed -i 's/^BATCH=off$/export BATCH=on/' "${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_block "export BATCH=on" batch
cycle_fixture_new
sed -i 's/^CHECKGPG=on$/export CHECKGPG=off  # c/' "${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_warn "export CHECKGPG=off with a comment" checkgpg-off
cycle_fixture_new
sed -i 's/^BATCH=off$/BATCH="off" # c/' "${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_none "a quoted off with a comment is fine" batch

# Any other form that assigns a key fails closed.
conf_form() {
	cycle_fixture_new
	printf '%s\n' "$1" >>"${R}/etc/slackpkg/slackpkg.conf"
	pf root
}
conf_form 'BATCH=$(echo on)'
expect_block "BATCH=\$(echo on) is unreadable" batch
assert_contains "the block names the key" BATCH "$(finding batch)"
conf_form 'BATCH+=on'
expect_block "BATCH+=on is unreadable" batch
conf_form 'BATCH=on&'
expect_block "BATCH=on& is unreadable" batch
conf_form 'BATCH=(on)'
expect_block "BATCH=(on) is unreadable" batch
cycle_fixture_new
printf 'MYBATCH=on\nFOO=x\n' >>"${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_none "MYBATCH=on is not BATCH" batch
conf_form 'X=1; BATCH=on'
expect_block "X=1; BATCH=on is unreadable" batch
conf_form 'BATCH=o"n"'
expect_block "BATCH=o\"n\" is unreadable" batch
conf_form 'DEFAULT_ANSWER=$A'
expect_block "DEFAULT_ANSWER=\$A is unreadable" batch
assert_contains "the block names DEFAULT_ANSWER" DEFAULT_ANSWER "$(finding batch)"
conf_form 'CHECKGPG=$(echo off)'
expect_warn "CHECKGPG=\$(...) is unreadable" checkgpg-off
conf_form 'TEMP=$HOME/tmp'
expect_block "TEMP=\$HOME/tmp is unreadable" space-block
assert_contains "the block names TEMP" TEMP "$(finding space-block)"
conf_form 'SLACKCFVERSION=$X'
expect_block "SLACKCFVERSION=\$X is unreadable" conf-outdated

# --- space ---
cycle_fixture_new
FAKE_DF_FREE=5242879 pf root
expect_block "5242879 KiB free" space-block
expect_none "a block has no warn" space-warn
FAKE_DF_FREE=5242880 pf root
expect_warn "5242880 KiB free" space-warn
expect_none "5242880 has no block" space-block
FAKE_DF_FREE=10485759 pf root
expect_warn "10485759 KiB free" space-warn
FAKE_DF_FREE=10485760 pf root
expect_none "10485760 KiB free: no warn" space-warn
expect_none "10485760 KiB free: no block" space-block
# TEMP that does not exist yet: the nearest existing parent is checked.
sed -i 's|^TEMP=.*|TEMP=/var/no/such/dir|' "${R}/etc/slackpkg/slackpkg.conf"
FAKE_DF_FREE=5242879 pf root
expect_block "missing TEMP uses its parent" space-block

# --- blacklist-gap ---
cycle_fixture_new
pkg_add foo-1.0-x86_64-1_xyz usr/bin/foo
pf root
expect_warn "tagged package with no blacklist line" blacklist-gap
assert_contains "the message names the package" "foo-1.0-x86_64-1_xyz" \
	"$(finding blacklist-gap)"
printf '[0-9]+_xyz\n' >>"${R}/etc/slackpkg/blacklist"
pf root
expect_none "a blacklist line covers it" blacklist-gap
cycle_fixture_new
printf '# [0-9]+_xyz\n' >>"${R}/etc/slackpkg/blacklist"
pkg_add foo-1.0-x86_64-1_xyz usr/bin/foo
pf root
expect_warn "a comment line does not cover it" blacklist-gap
cycle_fixture_new
pkg_add foo-1.0-x86_64-1 usr/bin/foo
pf root
expect_none "a stock package needs no blacklist line" blacklist-gap

# --- reboot-pending ---
cycle_fixture_new
FAKE_UNAME_R=6.18.45 pf root
expect_warn "running kernel differs from the installed one" reboot-pending
FAKE_UNAME_R=7.3.4 pf root
expect_none "running kernel is the installed one" reboot-pending

# --- run-interrupted ---
cycle_fixture_new
printf 'format=1\nstate=in-progress\nstep=upgrade_all\n' >"${R}/var/lib/slack-update/run-state"
pf user
expect_warn "user mode: in progress with no lock held" run-interrupted
assert_contains "the message names the step" "upgrade_all" "$(finding run-interrupted)"
pf root
expect_warn "root mode: in progress is interrupted" run-interrupted
hold_lock
pf user
expect_none "user mode: a run in progress is not interrupted" run-interrupted
release_lock
printf 'format=1\nstate=completed\n' >"${R}/var/lib/slack-update/run-state"
pf root
expect_none "a completed run is not interrupted" run-interrupted

# --- checkgpg-off ---
cycle_fixture_new
sed -i 's/^CHECKGPG=on$/CHECKGPG=off/' "${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_warn "CHECKGPG=off" checkgpg-off

# --- info ---
cycle_fixture_new
DISPLAY=:0 pf user
expect "graphical session in user mode" info graphical
assert_equal "an info leaves 0" 0 "${STATUS}"
WAYLAND_DISPLAY=wayland-0 pf user
expect "wayland session in user mode" info graphical
DISPLAY=:0 pf root
expect_none "graphical is user mode only" graphical

mkdir -p "${R}/sys/class/power_supply/AC" "${R}/sys/class/power_supply/BAT0"
printf 'Mains\n' >"${R}/sys/class/power_supply/AC/type"
printf '0\n' >"${R}/sys/class/power_supply/AC/online"
printf 'Battery\n' >"${R}/sys/class/power_supply/BAT0/type"
pf root
expect "no AC power" info battery
printf '1\n' >"${R}/sys/class/power_supply/AC/online"
pf root
expect_none "AC power online" battery

mkdir -p "${R}/etc/rc.d"
: >"${R}/etc/rc.d/rc.foo.new"
pf root
expect "a .new file left in /etc" info dotnew

# --- the order of the table ---
cycle_fixture_new
: >"${SLACK_UPDATE_LOCK_DIR}/slackpkg.1"
sed -i 's/^CHECKGPG=on$/CHECKGPG=off/' "${R}/etc/slackpkg/slackpkg.conf"
mkdir -p "${R}/etc/rc.d"
: >"${R}/etc/rc.d/rc.foo.new"
pf root
order=$(printf '%s\n' "${OUT}" | cut -f2 | tr '\n' ' ')
assert_equal "findings come in the order of the table" \
	"slackpkg-lock checkgpg-off dotnew " "${order}"

# --- cycle_ask ---
run_root --ask "Go on?" </dev/null
assert_equal "end of input is no" 1 "${STATUS}"
assert_contains "the prompt is printed" "Go on? [y/N] " "${OUT}"
run_root --ask "Go on?" <<<"y"
assert_equal "y is yes" 0 "${STATUS}"
run_root --ask "Go on?" <<<"Y"
assert_equal "Y is yes" 0 "${STATUS}"
run_root --ask "Go on?" <<<"yes"
assert_equal "yes is no" 1 "${STATUS}"
run_root --ask "Go on?" <<<""
assert_equal "an empty line is no" 1 "${STATUS}"
run_root --ask "Go on?" <<<"n"
assert_equal "n is no" 1 "${STATUS}"

# --- cycle_conf_get ---
cycle_config
printf 'A=1\nA="two"\n  B=%s\n#C=no\nC=3\n' "'x y'" >"${R}/etc/slackpkg/slackpkg.conf"
assert_equal "the last assignment wins, quotes removed" two "$(cycle_conf_get A)"
assert_equal "single quotes are removed" "x y" "$(cycle_conf_get B)"
assert_equal "a comment is not an assignment" 3 "$(cycle_conf_get C)"
assert_equal "a missing key is empty" "" "$(cycle_conf_get D)"
printf 'E=$(x)\n' >>"${R}/etc/slackpkg/slackpkg.conf"
cycle_conf_get E >/dev/null
assert_equal "an unreadable form returns 1" 1 "$?"

# --- every warning can be passed with --accepted ---
# The front end passes each confirmed warning to the root phase by code; a
# code missing from ROOT_WARN_CODES of the root phase would be a usage
# error (exit 64) after the password.
src_dir="${tests_dir}/../src"
codes=$(sed -n 's/^readonly ROOT_WARN_CODES="\(.*\)"$/\1/p' "${src_dir}/slack-update-root.in")
assert_equal "ROOT_WARN_CODES is found in the root phase" yes "$([ -n "${codes}" ] && echo yes)"
emitted=$(grep -o 'cycle_pf_emit warn [a-z-]*' "${src_dir}/cycle-common.sh" | sed 's/^cycle_pf_emit warn //' | sort -u)
assert_equal "warnings of the pre-flight are found" yes "$([ -n "${emitted}" ] && echo yes)"
for code in ${emitted}; do
	assert_equal "the warning ${code} is in ROOT_WARN_CODES" yes \
		"$(case " ${codes} " in *" ${code} "*) echo yes ;; esac)"
done

finish
