# slack-update - shared code of the slackpkg cycle
#
# Copyright (C) 2026 promano7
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

# This file is not run on its own. The build inserts it into slack-update and
# into slack-update-root at their cycle-common marker line.

# Build-time constants. Only "make check-root" fills them, to build a root
# phase whose paths all lie under a separate test root.
CY_BUILT_TEST_ROOT=""
CY_BUILT_UPDATE_GRUB=""

cycle_common_loaded() {
	return 0
}

# cycle_config - resolve every external command and path of the cycle into
# the CY_* variables. The SLACK_UPDATE_* overrides are read only in test mode
# (SLACK_UPDATE_TEST_MODE=1), and never when the real user is root.
cycle_config() {
	CY_TEST=0
	if [ "${SLACK_UPDATE_TEST_MODE:-}" = 1 ] && [ "${EUID}" -ne 0 ]; then
		CY_TEST=1
	fi

	CY_ROOT=${CY_BUILT_TEST_ROOT}
	CY_SLACKPKG=/usr/sbin/slackpkg
	CY_SU=/bin/su
	CY_SUDO=/usr/bin/sudo
	CY_TMUX=/usr/bin/tmux
	CY_UPDATE_GRUB=${CY_BUILT_UPDATE_GRUB:-/usr/sbin/update-grub}
	CY_DF=/bin/df
	CY_UNAME=/bin/uname
	CY_SCRIPT=/usr/bin/script
	CY_FLOCK=/usr/bin/flock
	CY_LOCK_DIR=/var/lock
	if [ -n "${CYCLE_ROOT_PHASE+x}" ]; then
		CY_ROOT_PHASE=${CYCLE_ROOT_PHASE}
	fi

	if [ "${CY_TEST}" -eq 1 ]; then
		CY_ROOT=${SLACK_UPDATE_ROOT:-${CY_ROOT}}
		CY_SLACKPKG=${SLACK_UPDATE_SLACKPKG:-${CY_SLACKPKG}}
		CY_SU=${SLACK_UPDATE_SU:-${CY_SU}}
		CY_SUDO=${SLACK_UPDATE_SUDO:-${CY_SUDO}}
		CY_TMUX=${SLACK_UPDATE_TMUX:-${CY_TMUX}}
		CY_UPDATE_GRUB=${SLACK_UPDATE_UPDATE_GRUB:-${CY_UPDATE_GRUB}}
		CY_DF=${SLACK_UPDATE_DF:-${CY_DF}}
		CY_UNAME=${SLACK_UPDATE_UNAME:-${CY_UNAME}}
		CY_SCRIPT=${SLACK_UPDATE_SCRIPT:-${CY_SCRIPT}}
		CY_LOCK_DIR=${SLACK_UPDATE_LOCK_DIR:-${CY_LOCK_DIR}}
		if [ -n "${CY_ROOT_PHASE+x}" ]; then
			CY_ROOT_PHASE=${SLACK_UPDATE_ROOT_PHASE:-${CY_ROOT_PHASE}}
		fi
	fi

	# A prefix of "/" is the empty prefix.
	while [ "${CY_ROOT%/}" != "${CY_ROOT}" ]; do
		CY_ROOT=${CY_ROOT%/}
	done
	CY_ETC=${CY_ROOT}/etc
	CY_PKG_DB=${CY_ROOT}/var/lib/pkgtools/packages
	CY_SLACKPKG_LIB=${CY_ROOT}/var/lib/slackpkg
	CY_STATE_DIR=${CY_ROOT}/var/lib/slack-update
	CY_LOG_DIR=${CY_ROOT}/var/log/slack-update
	CY_BOOT=${CY_ROOT}/boot
	CY_MODULES=${CY_ROOT}/lib/modules
	CY_FUNCTIONS_D=${CY_ROOT}/usr/libexec/slackpkg/functions.d
}

# cycle_print_config - print the resolved configuration, one NAME=value line
# each. Behind the hidden command --print-config, for the tests.
cycle_print_config() {
	local name
	for name in CY_TEST CY_ROOT CY_SLACKPKG CY_SU CY_SUDO CY_TMUX CY_UPDATE_GRUB \
		CY_DF CY_UNAME CY_SCRIPT CY_FLOCK CY_LOCK_DIR CY_ETC CY_PKG_DB \
		CY_SLACKPKG_LIB CY_STATE_DIR CY_LOG_DIR CY_BOOT CY_MODULES \
		CY_FUNCTIONS_D; do
		printf '%s=%s\n' "${name}" "${!name}"
	done
	if [ -n "${CY_ROOT_PHASE+x}" ]; then
		printf 'CY_ROOT_PHASE=%s\n' "${CY_ROOT_PHASE}"
	fi
}

# cycle_euid - the effective user id; SLACK_UPDATE_EUID stands in for it in
# test mode only.
cycle_euid() {
	if [ "${CY_TEST}" -eq 1 ] && [ -n "${SLACK_UPDATE_EUID+x}" ]; then
		printf '%s\n' "${SLACK_UPDATE_EUID}"
	else
		printf '%s\n' "${EUID}"
	fi
}

# cycle_env_refusal - print the reason and return 1 when the effective user
# is root and a SLACK_UPDATE_* variable is set, or when the root phase runs
# without root and outside test mode. Return 0 otherwise.
cycle_env_refusal() {
	local euid name
	euid=$(cycle_euid)
	if [ "${euid}" = 0 ]; then
		# Builtins only: this runs as root before the environment is cleaned.
		name=""
		while IFS= read -r name; do
			break
		done < <(compgen -v SLACK_UPDATE_)
		if [ -n "${name}" ]; then
			printf 'slack-update: refusing to run as root with %s set in the environment\n' \
				"${name}"
			return 1
		fi
	elif [ "${CY_TEST}" -eq 0 ] && [ "${PROGRAM_NAME}" = "slack-update-root" ]; then
		printf 'slack-update: %s needs root\n' "${PROGRAM_NAME}"
		return 1
	fi
	return 0
}

# cycle_term_value VALUE - print VALUE when it can be a terminal type (letters,
# digits and . _ + -), else vt100.
cycle_term_value() {
	case "$1" in
	"" | *[!A-Za-z0-9._+-]*) printf 'vt100\n' ;;
	*) printf '%s\n' "$1" ;;
	esac
}

# cycle_clean_env_ok - succeed when the exported variables are exactly PATH,
# LC_ALL, HOME and TERM with the values of the clean environment, ignoring
# the ones bash creates itself.
cycle_clean_env_ok() {
	local name value have_path=0 have_lc=0 have_home=0 have_term=0
	while IFS= read -r name; do
		value=${!name}
		case "${name}" in
		PWD | OLDPWD | SHLVL | _) ;;
		PATH)
			[ "${value}" = "/usr/sbin:/sbin:/usr/bin:/bin" ] || return 1
			have_path=1
			;;
		LC_ALL)
			[ "${value}" = "C" ] || return 1
			have_lc=1
			;;
		HOME)
			[ "${value}" = "/root" ] || return 1
			have_home=1
			;;
		TERM)
			[ "$(cycle_term_value "${value}")" = "${value}" ] || return 1
			have_term=1
			;;
		*) return 1 ;;
		esac
	done < <(compgen -e)
	# An exported function is part of the caller's environment too.
	while IFS= read -r name; do
		return 1
	done < <(declare -Fx)
	[ $((have_path + have_lc + have_home + have_term)) -eq 4 ]
}
