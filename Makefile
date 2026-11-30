# slack-update - update helper for Slackware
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

VERSION = 0.1.0

PREFIX  = /usr
BINDIR  = $(PREFIX)/bin
LIBEXECDIR = $(PREFIX)/libexec
DESTDIR =
SYSCONFDIR = /etc
DATADIR = $(PREFIX)/share
# Slackware keeps its pages here; /usr/share/man is a link to it.
MANDIR  = $(PREFIX)/man

BUILD_DIR = build

SCRIPTS = $(BUILD_DIR)/slack-update $(BUILD_DIR)/slack-update-root

# The tray icon, a C program that is not part of "all" or "install".
TRAY_PKGS = gio-2.0 dbusmenu-glib-0.4
TRAY_SOURCES = src/tray/main.c src/tray/state.c src/tray/log.c \
	src/tray/terminal.c src/tray/sni.c src/tray/menu.c
TRAY_DEFS = -DSU_VERSION='"$(VERSION)"' -DSU_BINDIR='"$(BINDIR)"' \
	-DSU_LIBEXECDIR='"$(LIBEXECDIR)"'
TRAY_CFLAGS = $(CFLAGS) -std=c99 -Wall -Wextra
TRAY_HEADERS = $(wildcard src/tray/*.h)
TRAY_TESTS =$(patsubst tests/tray/%.c,%,$(wildcard tests/tray/test_*.c))

# Sources linked into each C test besides its own file (never main.c).
# Adding a test means adding tests/tray/test_X.c and one variable:
#   TEST_test_X_SOURCES = src/tray/X.c
TEST_test_state_SOURCES = src/tray/state.c
TEST_test_log_SOURCES = src/tray/log.c
TEST_test_terminal_SOURCES = src/tray/terminal.c src/tray/log.c
TEST_test_sni_SOURCES = src/tray/sni.c src/tray/menu.c src/tray/log.c

# Helper programs of the shell tests, built into the same directory by the
# rule below but not named test_*, so test-c-units.sh does not run them.
TRAY_TEST_HELPERS = fake_watcher

# Every shell file in the repository, for the syntax check and the linter.
SHELL_SOURCES = src/slack-update.in src/slack-update-root.in \
	src/slack-update-terminal.in \
	src/cycle-common.sh src/elilo-common.sh src/sbo-common.sh src/csb-common.sh \
	tests/run-tests.sh tests/lib.sh \
	tests/broken-fixture.sh tests/fake-ldd.sh \
	tests/fake-slackpkg.sh tests/fake-flatpak.sh tests/fake-sbopkg.sh \
	tests/fake-clock.sh tests/fake-sleep.sh \
	tests/fake-bus.sh tests/fake-notify.sh tests/update-fixture.sh \
	tests/cycle-fixture.sh tests/elilo-fixture.sh tests/sbo-fixture.sh tests/csb-fixture.sh tests/fake-su.sh tests/fake-sudo.sh \
	tests/fake-tmux.sh tests/fake-update-grub.sh tests/fake-df.sh \
	tests/fake-uname.sh tests/fake-script.sh tests/fake-upgradepkg.sh tests/check-root.sh \
	tests/net-guard/git tests/net-guard/rsync \
	$(wildcard tests/test-*.sh) $(wildcard tests/tray/test-*.sh) \
	$(wildcard prototype/*.sh)

.PHONY: all check check-root check-tray tray lint install uninstall \
	install-tray uninstall-tray clean

all: $(SCRIPTS) $(BUILD_DIR)/slack-update.1

# Each script is its .in file with the version and the libexec directory
# filled in, the line "# @CYCLE_COMMON@" replaced by src/cycle-common.sh, the
# line "# @ELILO_COMMON@" by src/elilo-common.sh, the line "# @SBO_COMMON@" by
# src/sbo-common.sh and the line "# @CSB_COMMON@" by src/csb-common.sh.
$(BUILD_DIR)/slack-update: src/slack-update.in src/cycle-common.sh src/elilo-common.sh src/sbo-common.sh src/csb-common.sh Makefile
	mkdir -p $(BUILD_DIR)
	sed -e 's|@VERSION@|$(VERSION)|g' -e 's|@LIBEXECDIR@|$(LIBEXECDIR)|g' \
		-e '/^# @CYCLE_COMMON@$$/{r src/cycle-common.sh' -e 'd;}' \
		-e '/^# @ELILO_COMMON@$$/{r src/elilo-common.sh' -e 'd;}' \
		-e '/^# @SBO_COMMON@$$/{r src/sbo-common.sh' -e 'd;}' \
		-e '/^# @CSB_COMMON@$$/{r src/csb-common.sh' -e 'd;}' $< > $@
	chmod 755 $@

$(BUILD_DIR)/slack-update-root: src/slack-update-root.in src/cycle-common.sh src/elilo-common.sh src/sbo-common.sh src/csb-common.sh Makefile
	mkdir -p $(BUILD_DIR)
	sed -e 's|@VERSION@|$(VERSION)|g' -e 's|@LIBEXECDIR@|$(LIBEXECDIR)|g' \
		-e '/^# @CYCLE_COMMON@$$/{r src/cycle-common.sh' -e 'd;}' \
		-e '/^# @ELILO_COMMON@$$/{r src/elilo-common.sh' -e 'd;}' \
		-e '/^# @SBO_COMMON@$$/{r src/sbo-common.sh' -e 'd;}' \
		-e '/^# @CSB_COMMON@$$/{r src/csb-common.sh' -e 'd;}' $< > $@
	chmod 755 $@

# The man pages, with the version and the directories filled in.
$(BUILD_DIR)/%.1: man/%.1.in Makefile
	mkdir -p $(BUILD_DIR)
	sed -e 's|@VERSION@|$(VERSION)|g' -e 's|@LIBEXECDIR@|$(LIBEXECDIR)|g' \
		-e 's|@SYSCONFDIR@|$(SYSCONFDIR)|g' -e 's|@DATADIR@|$(DATADIR)|g' \
		$< > $@

check: all lint
	SLACK_UPDATE=$(CURDIR)/$(BUILD_DIR)/slack-update \
	SLACK_UPDATE_ROOT_PHASE_BUILT=$(CURDIR)/$(BUILD_DIR)/slack-update-root \
	EXPECTED_VERSION=$(VERSION) \
	bash tests/run-tests.sh
	@if pkg-config --exists $(TRAY_PKGS); then \
		$(MAKE) check-tray; \
	else \
		echo "check: gio-2.0 or dbusmenu-glib-0.4 not found; the tray tests were skipped"; \
	fi

tray: $(BUILD_DIR)/slack-update-tray $(BUILD_DIR)/slack-update-terminal \
		$(BUILD_DIR)/slack-update-tray.1

# The wrapper that keeps the terminal window open after a run.
$(BUILD_DIR)/slack-update-terminal: src/slack-update-terminal.in Makefile
	mkdir -p $(BUILD_DIR)
	sed -e 's|@VERSION@|$(VERSION)|g' -e 's|@LIBEXECDIR@|$(LIBEXECDIR)|g' \
		-e 's|@BINDIR@|$(BINDIR)|g' $< > $@
	chmod 755 $@

$(BUILD_DIR)/slack-update-tray: $(TRAY_SOURCES) $(TRAY_HEADERS) Makefile
	mkdir -p $(BUILD_DIR)
	$(CC) $(TRAY_CFLAGS) $(TRAY_DEFS) $(TRAY_SOURCES) -o $@ $(LDFLAGS) \
		$$(pkg-config --cflags --libs $(TRAY_PKGS))

# One C test program per tests/tray/test_*.c, linked with the sources named
# in its TEST_<name>_SOURCES variable.
.SECONDEXPANSION:

$(BUILD_DIR)/tray-tests/%: tests/tray/%.c $$(TEST_%_SOURCES) $(TRAY_HEADERS) Makefile
	mkdir -p $(BUILD_DIR)/tray-tests
	$(CC) $(TRAY_CFLAGS) $< $(TEST_$*_SOURCES) -o $@ $(LDFLAGS) \
		$$(pkg-config --cflags --libs $(TRAY_PKGS))

check-tray: tray \
		$(addprefix $(BUILD_DIR)/tray-tests/,$(TRAY_TESTS) $(TRAY_TEST_HELPERS))
	SLACK_UPDATE_TRAY_BUILT=$(CURDIR)/$(BUILD_DIR)/slack-update-tray \
	SLACK_UPDATE_TERMINAL_BUILT=$(CURDIR)/$(BUILD_DIR)/slack-update-terminal \
	TRAY_TEST_BIN=$(CURDIR)/$(BUILD_DIR)/tray-tests \
	EXPECTED_VERSION=$(VERSION) \
	bash tests/run-tests.sh tests/tray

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
	install -d $(DESTDIR)$(MANDIR)/man1
	install -m 644 $(BUILD_DIR)/slack-update.1 $(DESTDIR)$(MANDIR)/man1/slack-update.1

uninstall:
	rm -f $(DESTDIR)$(BINDIR)/slack-update
	rm -f $(DESTDIR)$(LIBEXECDIR)/slack-update/slack-update-root
	-rmdir $(DESTDIR)$(LIBEXECDIR)/slack-update
	rm -f $(DESTDIR)$(SYSCONFDIR)/xdg/autostart/slack-update-watch.desktop
	rm -f $(DESTDIR)$(MANDIR)/man1/slack-update.1

# The tray has install rules of its own, as it has build rules of its own.
TRAY_ICONS = running available failed none unknown

install-tray: tray
	install -d $(DESTDIR)$(BINDIR)
	install -m 755 $(BUILD_DIR)/slack-update-tray $(DESTDIR)$(BINDIR)/slack-update-tray
	install -d $(DESTDIR)$(LIBEXECDIR)/slack-update
	install -m 755 $(BUILD_DIR)/slack-update-terminal \
		$(DESTDIR)$(LIBEXECDIR)/slack-update/slack-update-terminal
	install -d $(DESTDIR)$(SYSCONFDIR)/xdg/autostart
	install -m 644 data/slack-update-tray.desktop \
		$(DESTDIR)$(SYSCONFDIR)/xdg/autostart/slack-update-tray.desktop
	install -d $(DESTDIR)$(MANDIR)/man1
	install -m 644 $(BUILD_DIR)/slack-update-tray.1 \
		$(DESTDIR)$(MANDIR)/man1/slack-update-tray.1
	install -d $(DESTDIR)$(DATADIR)/icons/hicolor/scalable/status
	for icon in $(TRAY_ICONS); do \
		install -m 644 data/icons/slack-update-$$icon.svg \
			$(DESTDIR)$(DATADIR)/icons/hicolor/scalable/status/slack-update-$$icon.svg \
			|| exit 1; \
	done

# The libexec directory also holds the root phase when "make install" was
# run, so it is removed only when it is empty.
uninstall-tray:
	rm -f $(DESTDIR)$(BINDIR)/slack-update-tray
	rm -f $(DESTDIR)$(LIBEXECDIR)/slack-update/slack-update-terminal
	-rmdir $(DESTDIR)$(LIBEXECDIR)/slack-update
	rm -f $(DESTDIR)$(SYSCONFDIR)/xdg/autostart/slack-update-tray.desktop
	rm -f $(DESTDIR)$(MANDIR)/man1/slack-update-tray.1
	for icon in $(TRAY_ICONS); do \
		rm -f $(DESTDIR)$(DATADIR)/icons/hicolor/scalable/status/slack-update-$$icon.svg; \
	done

clean:
	rm -rf $(BUILD_DIR)
