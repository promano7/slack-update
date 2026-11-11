#!/bin/bash
#
# make-slackpkg-fixture.sh - spike for the cycle test seam (Milestone 3)
#
# Builds a dummy Slackware mirror with test packages and a separate root
# directory, so that slackpkg can run a whole cycle without touching the real
# system. It must run as root, because makepkg and installpkg need it.
#
# After building, run slackpkg against the fixture like this:
#
#   ROOT=BASE/root slackpkg -dialog=off -batch=on -checkgpg=off \
#       -postinst=off -default_answer=n update
#
# Use -default_answer=n first and read the package list it prints. If ROOT were
# ever ignored, a "yes" answer to clean-system would act on the real system.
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

set -eu

# slackpkg parses the date in FILELIST.TXT, so it must not be translated.
export LC_ALL=C

if [ "$#" -ne 1 ]; then
	echo "Usage: make-slackpkg-fixture.sh BASE_DIRECTORY" >&2
	exit 64
fi
if [ "$(id -u)" -ne 0 ]; then
	echo "make-slackpkg-fixture: must run as root" >&2
	exit 2
fi
BASE=$1
MIRROR="${BASE}/mirror/slackware64-current"
ROOT_DIR="${BASE}/root"
WORK="${BASE}/pkgwork"

rm -rf "${BASE}/mirror" "${ROOT_DIR}" "${WORK}"
mkdir -p "${MIRROR}/slackware64/a" "${ROOT_DIR}" "${WORK}/out"

# make_pkg NAME VERSION -> ${WORK}/out/NAME-VERSION-noarch-1.txz
make_pkg() {
	local name=$1 version=$2 dir="${WORK}/${1}-${2}"
	mkdir -p "${dir}/usr/share/slack-update-test" "${dir}/install"
	echo "${name} ${version}" >"${dir}/usr/share/slack-update-test/${name}"
	printf '%s: %s (slack-update test package)\n' "${name}" "${name}" >"${dir}/install/slack-desc"
	(cd "${dir}" && /sbin/makepkg -l y -c n "${WORK}/out/${name}-${version}-noarch-1.txz" >/dev/null)
}

make_pkg su-test-alpha 1.0
make_pkg su-test-alpha 2.0
make_pkg su-test-beta 1.0
make_pkg su-test-gamma 1.0

# The mirror offers alpha 2.0 and beta 1.0. gamma is not in it.
cp "${WORK}/out/su-test-alpha-2.0-noarch-1.txz" "${WORK}/out/su-test-beta-1.0-noarch-1.txz" \
	"${MIRROR}/slackware64/a/"

cat >"${MIRROR}/ChangeLog.txt" <<'EOF'
Wed Nov 11 10:00:00 UTC 2026
a/su-test-alpha-2.0-noarch-1.txz:  Upgraded.
a/su-test-beta-1.0-noarch-1.txz:  Added.
a/su-test-gamma-1.0-noarch-1.txz:  Removed.
+--------------------------+
EOF

{
	for pkg in "${MIRROR}"/slackware64/a/*.txz; do
		echo "++========================================"
		echo "||"
		echo "||   Package:  ./a/$(basename "${pkg}")"
		echo "||"
		echo "++========================================"
		tar tvf "${pkg}"
		echo
	done
} | bzip2 >"${MIRROR}/slackware64/MANIFEST.bz2"

{
	for pkg in "${MIRROR}"/slackware64/a/*.txz; do
		name=$(basename "${pkg}" .txz)
		echo "PACKAGE NAME:  ${name}.txz"
		echo "PACKAGE LOCATION:  ./slackware64/a"
		echo "PACKAGE SIZE (compressed):  1 K"
		echo "PACKAGE SIZE (uncompressed):  1 K"
		echo "PACKAGE DESCRIPTION:"
		echo "${name%-*-*-*}: ${name%-*-*-*} (slack-update test package)"
		echo
	done
} >"${MIRROR}/slackware64/PACKAGES.TXT"

(
	cd "${MIRROR}"
	{
		date
		echo
		find . -type f ! -name FILELIST.TXT ! -name 'CHECKSUMS*' -printf '%M %n %u %g %s %TY-%Tm-%Td %TH:%TM %p\n' | sort -k8
	} >FILELIST.TXT
	find . -type f ! -name 'CHECKSUMS*' -print0 | sort -z | xargs -0 md5sum >CHECKSUMS.md5
	printf -- '-----BEGIN PGP SIGNATURE-----\nfixture, not a real signature\n-----END PGP SIGNATURE-----\n' >CHECKSUMS.md5.asc
)

# The separate root: slackpkg configuration, and alpha 1.0 and gamma 1.0 installed.
mkdir -p "${ROOT_DIR}/etc/slackpkg" "${ROOT_DIR}/var/lib/slackpkg" "${ROOT_DIR}/var/cache/packages"
cp /etc/slackpkg/slackpkg.conf /etc/slackpkg/blacklist "${ROOT_DIR}/etc/slackpkg/"
[ -d /etc/slackpkg/templates ] && cp -r /etc/slackpkg/templates "${ROOT_DIR}/etc/slackpkg/"
echo "file://${MIRROR}/" >"${ROOT_DIR}/etc/slackpkg/mirrors"
touch "${ROOT_DIR}/var/lib/slackpkg/current"

/sbin/installpkg --root "${ROOT_DIR}" "${WORK}/out/su-test-alpha-1.0-noarch-1.txz" >/dev/null
/sbin/installpkg --root "${ROOT_DIR}" "${WORK}/out/su-test-gamma-1.0-noarch-1.txz" >/dev/null

echo "mirror: ${MIRROR}"
echo "root:   ${ROOT_DIR}"
ls -la "${ROOT_DIR}/var/log" "${ROOT_DIR}/var/lib/pkgtools/packages" 2>&1
