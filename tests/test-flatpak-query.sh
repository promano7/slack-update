#!/bin/bash
#
# Tests of the shared Flatpak query and judgement of src/cycle-common.sh,
# against the fake Flatpak. The real flatpak is never run.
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
repo_dir=$(dirname "${tests_dir}")
# shellcheck source=tests/lib.sh
. "${tests_dir}/lib.sh"
# shellcheck source=src/cycle-common.sh
. "${repo_dir}/src/cycle-common.sh"

fake="${tests_dir}/fake-flatpak.sh"
work=$(mktemp -d)
trap 'rm -rf "${work}"' EXIT

CY_ROOT=""
CY_FLATPAK=${fake}
CY_FLATPAK_TIMEOUT=2

# present
CY_ROOT=/tmp/x CY_FLATPAK=/usr/bin/flatpak
cycle_flatpak_present
assert_equal "real program under a separate root" 1 "$?"
CY_ROOT=/tmp/x CY_FLATPAK=${fake}
cycle_flatpak_present
assert_equal "fake under a separate root" 0 "$?"
CY_ROOT="" CY_FLATPAK=/nonexistent
cycle_flatpak_present
assert_equal "missing program" 1 "$?"
CY_ROOT="" CY_FLATPAK=${fake}
cycle_flatpak_present
assert_equal "fake without a separate root" 0 "$?"

# masks
ref=app/org.a.App/x86_64/stable
masks() {
	cycle_flatpak_mask_match "${ref}" "$1"
	assert_equal "mask $1 masks" 0 "$?"
}
not_masks() {
	cycle_flatpak_mask_match "${ref}" "$1"
	assert_equal "mask $1 does not mask" 1 "$?"
}
for pattern in org.a.App 'org.a.*' app/org.a.App/x86_64/stable \
	org.a.App/x86_64 'org.a.App/*/stable' app/org.a.App; do
	masks "${pattern}"
done
for pattern in org.b.App runtime/org.a.App/x86_64/stable org.a.App/aarch64 \
	org.a.App/x86_64/beta 'org.[a].App' 'org.a.Ap?' runtime/org.a.App; do
	not_masks "${pattern}"
done
# A pattern with no "/" is an id, even when it reads like a kind.
for pattern in app runtime; do
	not_masks "${pattern}"
done
ref=app/app/x86_64/stable
masks app
ref=runtime/runtime/x86_64/1
masks runtime
not_masks app
ref=app/org.a.App/x86_64/stable

# pending

# new_fake [FILE=CONTENT ...] - a fresh fake directory with those files.
new_fake() {
	local pair
	FAKE_FLATPAK_DIR=$(mktemp -d "${work}/fake.XXXXXX")
	export FAKE_FLATPAK_DIR
	for pair in "$@"; do
		printf '%s' "${pair#*=}" >"${FAKE_FLATPAK_DIR}/${pair%%=*}"
	done
}

# answer NAME ANSWER COUNT [FILE=CONTENT ...] - check the answer and the
# number of refs of the system installation.
answer() {
	local name=$1 want=$2 count=$3
	shift 3
	new_fake "$@"
	cycle_flatpak_pending system
	assert_equal "${name}: return" 0 "$?"
	assert_equal "${name}: answer" "${want}" "${FP_ANSWER}"
	assert_equal "${name}: count" "${count}" "${FP_COUNT}"
}

NL=$'\n'
answer "no lines" none 0 remote-ls.system.stdout=""
answer "two refs" available 2 \
	"remote-ls.system.stdout=app/a/x86_64/s${NL}runtime/b/x86_64/1${NL}"
answer "warning on stderr" none 0 remote-ls.system.stderr="warning: x"
answer "exit 1" failed 0 remote-ls.system.stderr="error: y" remote-ls.system.status=1
answer "malformed line" failed 0 "remote-ls.system.stdout=Looking for updates${NL}"
answer "too few fields" failed 0 "remote-ls.system.stdout=app/a/x86_64${NL}"
answer "mixed good and bad" failed 0 \
	"remote-ls.system.stdout=app/a/x86_64/s${NL}Looking for updates${NL}"
answer "timeout" timeout 0 remote-ls.system.sleep=5
answer "all masked" none 0 "remote-ls.system.stdout=app/a/x86_64/s${NL}" \
	"mask.system.stdout=  a${NL}"
answer "mask line with no indent is no pattern" available 1 \
	"remote-ls.system.stdout=app/a/x86_64/s${NL}" "mask.system.stdout=Masks${NL}a${NL}"
answer "mask query fails" failed 0 "remote-ls.system.stdout=app/a/x86_64/s${NL}" \
	mask.system.status=1

answer "one of two masked" available 1 \
	"remote-ls.system.stdout=app/a/x86_64/s${NL}app/b/x86_64/s${NL}" \
	"mask.system.stdout=  a${NL}"
assert_equal "one of two masked: refs" app/b/x86_64/s "${FP_REFS}"

calls=$(cat "${FAKE_FLATPAK_DIR}/calls.log")
assert_contains "query options" \
	"remote-ls --updates --system --all --columns=ref" "${calls}"
assert_contains "C locale" "LC_ALL=C" "${calls}"
case "${calls}" in
*--cached* | *-y* | *--noninteractive* | *--assumeyes*)
	fail "no unattended option" "calls: ${calls}"
	;;
*) pass "no unattended option" ;;
esac

# The user installation has its own answer, and its own mask list.
new_fake "remote-ls.user.stdout=app/u/x86_64/s${NL}" \
	"remote-ls.system.stdout=app/s/x86_64/s${NL}" "mask.user.stdout=  u${NL}"
cycle_flatpak_pending user
assert_equal "user: all masked" none "${FP_ANSWER}"
cycle_flatpak_pending system
assert_equal "system: not masked by the user list" available "${FP_ANSWER}"

# A descriptor that the caller holds is not passed on.
new_fake "remote-ls.system.run=ls /proc/self/fd >\"${work}/fds\""
exec 8>"${work}/held"
cycle_flatpak_pending system
exec 8>&-
case " $(tr '\n' ' ' <"${work}/fds") " in
*" 8 "*) fail "descriptor 8 closed" "the fake saw descriptor 8" ;;
*) pass "descriptor 8 closed" ;;
esac

# commits and changed
new_fake "list.system.stdout=r1	aaa${NL}r2	bbb${NL}"
assert_equal "commits" "r1	aaa${NL}r2	bbb" "$(cycle_flatpak_commits system)"
assert_contains "commits options" "list --system --all --columns=ref,active" \
	"$(cat "${FAKE_FLATPAK_DIR}/calls.log")"
new_fake list.user.status=3
cycle_flatpak_commits user >/dev/null
assert_equal "commits exit code" 3 "$?"

assert_equal "changed: none" 0 "$(cycle_flatpak_changed "r1 aaa" "r1 aaa")"
assert_equal "changed: one" 1 "$(cycle_flatpak_changed "r1 aaa" "r1 bbb")"
assert_equal "changed: new ref" 1 "$(cycle_flatpak_changed "r1 aaa" "r1 aaa${NL}r2 ccc")"
assert_equal "changed: removed ref" 1 "$(cycle_flatpak_changed "r1 aaa${NL}r2 ccc" "r1 aaa")"
assert_equal "changed: two" 2 "$(cycle_flatpak_changed "r1 aaa${NL}r2 ccc" "r1 bbb${NL}r2 ddd")"
assert_equal "changed: empty lists" 0 "$(cycle_flatpak_changed "" "")"

# judge
BEFORE="r1 aaa"
AFTER_SAME="r1 aaa"
AFTER_NEW="r1 bbb"
PROMPT='Proceed with these changes to the user installation? [Y/n]: '

# judge NAME WANT EXIT AFTER LOG-TEXT [SCOPE]
judge() {
	local log="${work}/judge.log"
	printf '%s' "$5" >"${log}"
	assert_equal "judge: $1" "$2" \
		"$(cycle_flatpak_judge "${6:-user}" "$3" "${log}" "${BEFORE}" "$4")"
}

judge "success with changes" done 0 "${AFTER_NEW}" "${PROMPT}"
judge "success without changes" unchanged 0 "${AFTER_SAME}" "Nothing to do."
judge "answered no" declined 1 "${AFTER_SAME}" "${PROMPT}"
judge "answered no with carriage returns" declined 1 "${AFTER_SAME}" "${PROMPT}"$'\r\n'
judge "wrong key, then no" declined 1 "${AFTER_SAME}" "${PROMPT}${PROMPT}"
judge "accepted, then failed" failed 1 "${AFTER_SAME}" "${PROMPT} Updating 1/3"
judge "accepted, then an error" failed 1 "${AFTER_SAME}" "${PROMPT} error: no space"
judge "error in capitals" failed 1 "${AFTER_SAME}" "${PROMPT} ERROR: no space"
judge "error with no prompt" failed 1 "${AFTER_SAME}" "error: cannot load summary"
judge "some refs changed" failed 1 "${AFTER_NEW}" "${PROMPT}"
judge "other installation" failed 1 "${AFTER_SAME}" \
	"Proceed with these changes to the system installation? [Y/n]: "
judge "program not loadable" failed 127 "${AFTER_SAME}" \
	"flatpak: error while loading shared libraries"
judge "error before the last prompt" declined 1 "${AFTER_SAME}" \
	"error: x${NL}${PROMPT}${PROMPT}"
judge "system scope" declined 1 "${AFTER_SAME}" \
	"Proceed with these changes to the system installation? [Y/n]: " system
assert_equal "judge: missing log" failed \
	"$(cycle_flatpak_judge user 1 "${work}/none" "${BEFORE}" "${AFTER_SAME}")"

judge "error before the prompt on its line" declined 1 "${AFTER_SAME}" "error: x ${PROMPT}"
judge "work on a later line" failed 1 "${AFTER_SAME}" "${PROMPT}${NL}done${NL}Updating 1/3${NL}"
judge "an error split by a line end is no error" declined 1 "${AFTER_SAME}" "${PROMPT}err${NL}or"
printf 'Proceed with these changes to the user\0 installation? [Y/n]: ' >"${work}/nul.log"
assert_equal "judge: a NUL byte inside the question" declined \
	"$(cycle_flatpak_judge user 1 "${work}/nul.log" "${BEFORE}" "${AFTER_SAME}")"

# A failed long download leaves a log of several MB, and the run waits for the
# judgement with its lock held. Progress lines end in a carriage return, so
# without them the whole log can be one line.
# judge_big NAME WANT - judge big.log in another shell, within 5 seconds.
judge_big() {
	assert_equal "judge, a log of several MB: $1" "$2" \
		"$(timeout 5 bash -c '. "$1"; shift; cycle_flatpak_judge "$@"' _ \
			"${repo_dir}/src/cycle-common.sh" user 1 "${work}/big.log" "${BEFORE}" "${AFTER_SAME}")"
}
progress() {
	yes $'Downloading org.a.App 12% 1.2 MB/s\r' | head -c 5000000
}
{ progress; printf '%s' "${PROMPT}"; } >"${work}/big.log"
judge_big "the question last" declined
{ printf '%s' "${PROMPT}"; progress; printf 'error: no space\n'; } >"${work}/big.log"
judge_big "an error after the question, on one line" failed
{ printf '%s' "${PROMPT}"; progress | tr '\r' '\n'; printf 'Updating 1/3\n'; } >"${work}/big.log"
judge_big "work after the question, on many lines" failed
{ printf '%s' "${PROMPT}"; progress; } >"${work}/big.log"
judge_big "the question, then only progress" declined
yes "${PROMPT}" | tr -d '\n' | head -c 5000000 >"${work}/big.log"
judge_big "the question many times on one line" declined

# A Ctrl+C while the input is discarded stops the step before Flatpak starts.
# shellcheck disable=SC2329 # the step_ functions are passed to cycle_flatpak_step by name
assert_equal "flush: a signal during it, the update does not run" "cancelled" "$(
	cycle_flush_input() { flush_signal=1; }
	flush_signal=0
	step_cancelled() { [ "${flush_signal}" -eq 1 ] && printf 'cancelled'; }
	step_run() { printf 'ran'; SP_EXIT=0; }
	step_journal() { :; }
	step_end() { :; }
	new_fake "remote-ls.user.stdout=app/a/x86_64/s${NL}" "list.user.stdout=r1	aaa${NL}"
	cycle_flatpak_step user "${work}/flush.log" step_cancelled step_run step_journal step_end |
		sed -e '/ref(s) to update/d'
)"

# Input that is not a terminal is never discarded: it may be a script's answers.
assert_equal "flush: input that is no terminal stays" kept \
	"$(printf 'kept\n' | { cycle_flush_input; cat; })"

finish
