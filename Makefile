# slack-update - update helper for Slackware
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

VERSION = 0.0.1

PREFIX  = /usr
BINDIR  = $(PREFIX)/bin
LIBEXECDIR = $(PREFIX)/libexec
DESTDIR =
SYSCONFDIR = /etc

BUILD_DIR = build

SCRIPTS = $(BUILD_DIR)/slack-update $(BUILD_DIR)/slack-update-root

# Every shell file in the repository, for the syntax check and the linter.
SHELL_SOURCES = src/slack-update.in src/slack-update-root.in \
	src/cycle-common.sh tests/run-tests.sh tests/lib.sh \
	tests/broken-fixture.sh tests/fake-ldd.sh \
	tests/fake-slackpkg.sh tests/fake-clock.sh tests/fake-sleep.sh \
	tests/fake-bus.sh tests/fake-notify.sh tests/update-fixture.sh \
	tests/cycle-fixture.sh tests/fake-su.sh tests/fake-sudo.sh \
	tests/fake-tmux.sh tests/fake-update-grub.sh tests/fake-df.sh \
	tests/fake-uname.sh tests/fake-script.sh tests/check-root.sh \
	$(wildcard tests/test-*.sh) $(wildcard prototype/*.sh)

.PHONY: all check check-root lint install uninstall clean

all: $(SCRIPTS)

# Each script is its .in file with the version and the libexec directory
# filled in and the line "# @CYCLE_COMMON@" replaced by src/cycle-common.sh.
$(BUILD_DIR)/slack-update: src/slack-update.in src/cycle-common.sh Makefile
	mkdir -p $(BUILD_DIR)
	sed -e 's|@VERSION@|$(VERSION)|g' -e 's|@LIBEXECDIR@|$(LIBEXECDIR)|g' \
		-e '/^# @CYCLE_COMMON@$$/{r src/cycle-common.sh' -e 'd;}' $< > $@
	chmod 755 $@

$(BUILD_DIR)/slack-update-root: src/slack-update-root.in src/cycle-common.sh Makefile
	mkdir -p $(BUILD_DIR)
	sed -e 's|@VERSION@|$(VERSION)|g' -e 's|@LIBEXECDIR@|$(LIBEXECDIR)|g' \
		-e '/^# @CYCLE_COMMON@$$/{r src/cycle-common.sh' -e 'd;}' $< > $@
	chmod 755 $@

check: all lint
	SLACK_UPDATE=$(CURDIR)/$(BUILD_DIR)/slack-update \
	SLACK_UPDATE_ROOT_PHASE_BUILT=$(CURDIR)/$(BUILD_DIR)/slack-update-root \
	EXPECTED_VERSION=$(VERSION) \
	bash tests/run-tests.sh

# The cycle test with the real slackpkg in a separate root. It needs root and
# is run by hand: "make" as your user first, then "sudo make check-root". It
# has no prerequisite, so that a make run as root writes nothing here; the
# script refuses when the build is missing or older than its sources.
check-root:
	CHECK_ROOT_VERSION=$(VERSION) CHECK_ROOT_LIBEXECDIR=$(LIBEXECDIR) \
	bash tests/check-root.sh

# bash -n always runs. shellcheck is not part of stock Slackware, so it runs
# only when it is installed.
lint:
	@for file in $(SHELL_SOURCES); do \
		bash -n "$$file" || exit 1; \
	done
	@if command -v shellcheck >/dev/null 2>&1; then \
		shellcheck --shell=bash $(SHELL_SOURCES); \
	else \
		echo "lint: shellcheck is not installed, only the syntax was checked"; \
	fi

install: all
	install -d $(DESTDIR)$(BINDIR)
	install -m 755 $(BUILD_DIR)/slack-update $(DESTDIR)$(BINDIR)/slack-update
	install -d $(DESTDIR)$(LIBEXECDIR)/slack-update
	install -m 755 $(BUILD_DIR)/slack-update-root \
		$(DESTDIR)$(LIBEXECDIR)/slack-update/slack-update-root
	install -d $(DESTDIR)$(SYSCONFDIR)/xdg/autostart
	install -m 644 data/slack-update-watch.desktop \
		$(DESTDIR)$(SYSCONFDIR)/xdg/autostart/slack-update-watch.desktop

uninstall:
	rm -f $(DESTDIR)$(BINDIR)/slack-update
	rm -f $(DESTDIR)$(LIBEXECDIR)/slack-update/slack-update-root
	-rmdir $(DESTDIR)$(LIBEXECDIR)/slack-update
	rm -f $(DESTDIR)$(SYSCONFDIR)/xdg/autostart/slack-update-watch.desktop

clean:
	rm -rf $(BUILD_DIR)
