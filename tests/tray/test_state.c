/*
 * tests of the status file and the run state of the tray
 *
 * Copyright (C) 2026 Pablo Romano Gómez
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program.  If not, see <https://www.gnu.org/licenses/>.
 */

#define _DEFAULT_SOURCE
#define _POSIX_C_SOURCE 200809L

#include "../../src/tray/state.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#include <dirent.h>

static int n_tests, n_failed;
static char dir[256];

static void ok(int cond, const char *text)
{
	n_tests++;
	if (!cond)
		n_failed++;
	printf("%s %d - %s\n", cond ? "ok" : "not ok", n_tests, text);
}

static void put(const char *name, const char *content, size_t len)
{
	char path[512];
	FILE *f;

	snprintf(path, sizeof(path), "%s/%s", dir, name);
	f = fopen(path, "wb");
	if (f == NULL) {
		perror(path);
		exit(1);
	}
	fwrite(content, 1, len, f);
	fclose(f);
}

static void putstr(const char *name, const char *content)
{
	put(name, content, strlen(content));
}

static char *path_of(const char *name)
{
	static char p[4][512];
	static int i;

	i = (i + 1) % 4;
	snprintf(p[i], sizeof(p[i]), "%s/%s", dir, name);
	return p[i];
}

/* A status file with the fields given; NULL keeps the default. */
static void status(const char *state, const char *reason, const char *checked,
	const char *failures, const char *since, const char *notified, const char *format)
{
	char buf[1024];

	snprintf(buf, sizeof(buf),
		"format=%s\nstate=%s\nreason=%s\ndetail=text\nchecked=%s\nsucceeded=1762950000\n"
		"failures=%s\nfailing_since=%s\nnotified=%s\n",
		format, state, reason, checked, failures, since, notified);
	putstr("status", buf);
}

/* A status file as `slack-update check` writes it, with the Flatpak keys and
 * slackpkg_updates. */
static void with_flatpak(const char *state, const char *reason, const char *failures,
	const char *since, const char *notified, const char *flatpak, const char *refs,
	const char *partial)
{
	char buf[1024];

	snprintf(buf, sizeof(buf),
		"format=1\nstate=%s\nreason=%s\ndetail=text\nchecked=1762950002\n"
		"succeeded=1762950000\nfailures=%s\nfailing_since=%s\nnotified=%s\n"
		"flatpak=%s\nflatpak_refs=%s\npartial=%s\nslackpkg_updates=1\n",
		state, reason, failures, since, notified, flatpak, refs, partial);
	putstr("status", buf);
}

/* A status file as `slack-update check` writes it, with the SBo keys. */
static void with_sbo(const char *state, const char *reason, const char *failures,
	const char *since, const char *notified, const char *sbo, const char *packages,
	const char *sbo_notified, const char *partial)
{
	char buf[1024];

	snprintf(buf, sizeof(buf),
		"format=1\nstate=%s\nreason=%s\ndetail=text\nchecked=1762950002\n"
		"succeeded=1762950000\nfailures=%s\nfailing_since=%s\nnotified=%s\n"
		"sbo=%s\nsbo_packages=%s\nsbo_repo=\nsbo_unsupported=\nsbo_notified=%s\n"
		"partial=%s\nslackpkg_updates=1\n",
		state, reason, failures, since, notified, sbo, packages, sbo_notified, partial);
	putstr("status", buf);
}

/* A status file with the csb keys. */
static void with_csb(const char *state, const char *reason, const char *failures,
	const char *since, const char *csb, const char *partial)
{
	char buf[1024];

	snprintf(buf, sizeof(buf),
		"format=1\nstate=%s\nreason=%s\ndetail=\nchecked=1762950002\n"
		"succeeded=1762950000\nfailures=%s\nfailing_since=%s\nnotified=none\n"
		"csb=%s\ncsb_packages=0\ncsb_branch=master\ncsb_unsupported=\n"
		"partial=%s\nslackpkg_updates=0\n",
		state, reason, failures, since, csb, partial);
	putstr("status", buf);
}

static int unknown(const char *text)
{
	struct su_status st;
	int rc = su_status_read(path_of("status"), &st);

	ok(rc == -1 && st.state == SU_CHECK_UNKNOWN, text);
	return rc;
}

static int probe_calls, probe_answer;

static int fake_probe(const char *p)
{
	(void)p;
	probe_calls++;
	return probe_answer;
}

static void test_status(void)
{
	struct su_status st;

	status("updates-available", "", "1762950000", "0", "", "none", "1");
	ok(su_status_read(path_of("status"), &st) == 0 && st.state == SU_CHECK_AVAILABLE &&
		st.checked == 1762950000 && st.failing_since == 0, "updates-available is valid");
	status("no-new-updates", "", "1762950001", "0", "", "none", "1");
	ok(su_status_read(path_of("status"), &st) == 0 && st.state == SU_CHECK_NONE &&
		st.checked == 1762950001, "no-new-updates is valid");
	status("check-failed", "mirror-unreachable", "1762950002", "3", "1762951200", "check-failed", "1");
	ok(su_status_read(path_of("status"), &st) == 0 && st.state == SU_CHECK_FAILED &&
		st.failing_since == 1762951200, "check-failed is valid");

	unlink(path_of("status"));
	unknown("no file is unknown");
	mkdir(path_of("status"), 0755);
	unknown("a directory is unknown");
	rmdir(path_of("status"));

	status("no-new-updates", "", "1", "0", "", "none", "1");
	putstr("status", "format=1\r\nstate=no-new-updates\n");
	unknown("a carriage return is unknown");
	status("no-new-updates", "", "1", "0", "", "none", "1");
	{
		char buf[1200];
		FILE *f = fopen(path_of("status"), "r");
		size_t n = fread(buf, 1, sizeof(buf) - 20, f);

		fclose(f);
		memcpy(buf + n, "state=none\n", 11);
		put("status", buf, n + 11);
		unknown("a repeated key is unknown");
		memcpy(buf + n, "extra_key=1\n", 12);
		put("status", buf, n + 12);
		ok(su_status_read(path_of("status"), &st) == 0, "an unknown key is ignored");
	}
	putstr("status", "format=1\nstate=no-new-updates\nreason=\ndetail=a\xff" "b\nchecked=5\n"
		"succeeded=5\nfailures=0\nfailing_since=\nnotified=none");
	ok(su_status_read(path_of("status"), &st) == 0 && st.checked == 5,
		"a byte 0xff in detail and no final newline are valid");
	putstr("status", "format=1\nstate=no-new-updates\nreason=\ndetail=\nchecked=5\n"
		"succeeded=5\nfailures=0\nfailing_since=\n");
	unknown("a missing notified is unknown");
	putstr("status", "format=1\nstate=no-new-updates\nreason=\n\ndetail=\nchecked=5\n");
	unknown("an empty line is unknown");

	status("no-new-updates", "", "1", "0", "", "none", "2");
	unknown("format=2 is unknown");
	status("unknown", "", "1", "0", "", "none", "1");
	unknown("state=unknown is unknown");
	status("no-new-updates", "", "0123", "0", "", "none", "1");
	unknown("checked=0123 is unknown");
	status("no-new-updates", "", "", "0", "", "none", "1");
	unknown("an empty checked is unknown");
	status("no-new-updates", "", "1234567890123456789", "0", "", "none", "1");
	unknown("a 19-digit checked is unknown");
	status("no-new-updates", "", "1", "0", "5", "none", "1");
	unknown("failures=0 with failing_since is unknown");
	status("check-failed", "timeout", "1", "2", "", "none", "1");
	unknown("failures=2 with an empty failing_since is unknown");
	status("no-new-updates", "", "1", "0", "", "maybe", "1");
	unknown("notified=maybe is unknown");
	status("no-new-updates", "timeout", "1", "0", "", "none", "1");
	unknown("no-new-updates with a reason is unknown");
	status("check-failed", "bogus", "1", "0", "", "none", "1");
	unknown("check-failed with reason=bogus is unknown");
	status("check-failed", "", "1", "0", "", "none", "1");
	unknown("check-failed without a reason is unknown");

	with_flatpak("check-failed", "flatpak-failed", "1", "1762951200", "check-failed",
		"failed", "", "flatpak-failed");
	ok(su_status_read(path_of("status"), &st) == 0 && st.state == SU_CHECK_FAILED &&
		st.failing_since == 1762951200, "check-failed with flatpak-failed is valid");
	with_flatpak("check-failed", "flatpak-timeout", "1", "1762951200", "check-failed",
		"timeout", "", "flatpak-timeout");
	ok(su_status_read(path_of("status"), &st) == 0 && st.state == SU_CHECK_FAILED &&
		st.failing_since == 1762951200, "check-failed with flatpak-timeout is valid");
	with_flatpak("updates-available", "", "0", "", "none", "available", "3",
		"flatpak-failed");
	ok(su_status_read(path_of("status"), &st) == 0 && st.state == SU_CHECK_AVAILABLE &&
		st.failing_since == 0, "updates-available with the Flatpak keys is valid");
	with_flatpak("no-new-updates", "", "0", "", "none", "none", "0", "");
	ok(su_status_read(path_of("status"), &st) == 0 && st.state == SU_CHECK_NONE &&
		st.checked == 1762950002, "no-new-updates with the Flatpak keys is valid");
	with_flatpak("check-failed", "flatpak-other", "1", "1762951200", "check-failed",
		"failed", "", "flatpak-other");
	unknown("check-failed with reason=flatpak-other is unknown");

	with_sbo("check-failed", "sbo-failed", "1", "1762951200", "check-failed",
		"failed", "", "", "sbo-failed");
	ok(su_status_read(path_of("status"), &st) == 0 && st.state == SU_CHECK_FAILED &&
		st.failing_since == 1762951200, "check-failed with sbo-failed is valid");
	with_sbo("check-failed", "sbo-timeout", "1", "1762951200", "check-failed",
		"timeout", "", "", "sbo-timeout");
	ok(su_status_read(path_of("status"), &st) == 0 && st.state == SU_CHECK_FAILED &&
		st.failing_since == 1762951200, "check-failed with sbo-timeout is valid");
	with_sbo("updates-available", "", "0", "", "none", "available", "2", "",
		"flatpak-failed,sbo-failed");
	ok(su_status_read(path_of("status"), &st) == 0 && st.state == SU_CHECK_AVAILABLE &&
		st.failing_since == 0, "updates-available with the SBo keys is valid");
	with_sbo("no-new-updates", "", "0", "", "none", "unsupported", "0",
		"other-repository 3796341c94a76ea4da1c352584a599463d13a380 1795000000", "");
	ok(su_status_read(path_of("status"), &st) == 0 && st.state == SU_CHECK_NONE &&
		st.checked == 1762950002, "no-new-updates with the SBo keys is valid");
	with_sbo("check-failed", "sbo-other", "1", "1762951200", "check-failed",
		"failed", "", "", "sbo-other");
	unknown("check-failed with reason=sbo-other is unknown");

	with_csb("check-failed", "csb-failed", "1", "1762951200", "failed", "");
	ok(su_status_read(path_of("status"), &st) == 0 && st.state == SU_CHECK_FAILED &&
		st.failing_since == 1762951200, "check-failed with csb-failed is valid");
	with_csb("check-failed", "csb-timeout", "1", "1762951200", "failed", "");
	ok(su_status_read(path_of("status"), &st) == 0 && st.state == SU_CHECK_FAILED &&
		st.failing_since == 1762951200, "check-failed with csb-timeout is valid");
	with_csb("check-failed", "update-needed", "1", "1762951200", "absent", "");
	ok(su_status_read(path_of("status"), &st) == 0 && st.state == SU_CHECK_FAILED &&
		st.failing_since == 1762951200, "check-failed with update-needed is valid");
	with_csb("updates-available", "", "0", "", "available", "csb-failed");
	ok(su_status_read(path_of("status"), &st) == 0 && st.state == SU_CHECK_AVAILABLE,
		"updates-available with the csb keys is valid");
	with_csb("check-failed", "csb-other", "1", "1762951200", "failed", "");
	unknown("check-failed with reason=csb-other is unknown");
}

static void test_run(void)
{
	unlink(path_of("run-state"));
	probe_calls = 0;
	probe_answer = 1;
	ok(su_run_read(dir, fake_probe) == SU_RUN_NONE && probe_calls == 0, "no run-state is none");
	putstr("run-state", "format=1\nstate=completed\n");
	ok(su_run_read(dir, fake_probe) == SU_RUN_NONE && probe_calls == 0, "completed is none");
	putstr("run-state", "format=1\nstate=in-progress\nbroken line\n");
	ok(su_run_read(dir, fake_probe) == SU_RUN_NONE && probe_calls == 0, "a damaged file is none");
	putstr("run-state", "format=1\nstate=in-progress\nstate=completed\n");
	ok(su_run_read(dir, fake_probe) == SU_RUN_NONE && probe_calls == 0, "a repeated key is none");
	putstr("run-state", "format=2\nstate=in-progress\n");
	ok(su_run_read(dir, fake_probe) == SU_RUN_NONE && probe_calls == 0, "format=2 is none");
	putstr("run-state", "state=in-progress\n");
	ok(su_run_read(dir, fake_probe) == SU_RUN_NONE && probe_calls == 0, "no format is none");
	putstr("run-state", "format=1\nstate=in-progress\nstep=upgrade\nfuture_key=x\n");
	ok(su_run_read(dir, fake_probe) == SU_RUN_GOING && probe_calls == 1,
		"in-progress with the lock held is going");
	probe_answer = 0;
	ok(su_run_read(dir, fake_probe) == SU_RUN_STOPPED && probe_calls == 2,
		"in-progress with the lock free is stopped");
}

static void test_user_run(void)
{
	unlink(path_of("upgrade-exit"));
	probe_calls = 0;
	probe_answer = 1;
	ok(su_user_run_going(dir, fake_probe) == 1 && probe_calls == 1,
		"the lock held and no upgrade-exit is going");
	probe_answer = 0;
	ok(su_user_run_going(dir, fake_probe) == 0 && probe_calls == 2,
		"the lock free is not going");
	putstr("upgrade-exit", "format=1\nexit=0\n");
	probe_answer = 1;
	ok(su_user_run_going(dir, fake_probe) == 0 && probe_calls == 2,
		"an existing upgrade-exit is not going");
	unlink(path_of("upgrade-exit"));
}

static int count_entries(void)
{
	DIR *d = opendir(dir);
	struct dirent *e;
	int n = 0;

	while ((e = readdir(d)) != NULL)
		if (strcmp(e->d_name, ".") != 0 && strcmp(e->d_name, "..") != 0)
			n++;
	closedir(d);
	return n;
}

static void test_probe(void)
{
	char cmd[1024];
	int before = count_entries(), i, held = 0;

	ok(su_lock_probe(path_of("nolock")) == 0, "a missing lock is free");
	ok(count_entries() == before, "the probe created nothing");
	putstr("lock", "");
	ok(su_lock_probe(path_of("lock")) == 0, "a free lock is free");
	snprintf(cmd, sizeof(cmd), "flock -x '%s' sleep 2 &", path_of("lock"));
	if (system(cmd) != 0)
		perror("system");
	for (i = 0; i < 40 && !held; i++) {
		held = su_lock_probe(path_of("lock"));
		if (!held)
			usleep(100000);
	}
	ok(held == 1, "a lock held by another process is held");
	for (i = 0; i < 100 && su_lock_probe(path_of("lock")); i++)
		usleep(100000);
	ok(su_lock_probe(path_of("lock")) == 0, "the lock is free again after the holder ends");
	putstr("locked", "");
	chmod(path_of("locked"), 0);
	ok(su_lock_probe(path_of("locked")) == 1, "a lock with mode 000 is held");
	chmod(path_of("locked"), 0644);
	ok(count_entries() == before + 2, "the probes created nothing");
}

static void test_display(void)
{
	static const enum su_check checks[] = { SU_CHECK_UNKNOWN, SU_CHECK_NONE, SU_CHECK_AVAILABLE,
		SU_CHECK_FAILED };
	static const enum su_display shown[] = { SU_SHOW_UNKNOWN, SU_SHOW_NONE, SU_SHOW_AVAILABLE,
		SU_SHOW_FAILED };
	struct su_status st = { SU_CHECK_UNKNOWN, 0, 0 };
	int i, good = 1;

	for (i = 0; i < 4; i++) {
		st.state = checks[i];
		if (su_display_pick(&st, SU_RUN_GOING) != SU_SHOW_RUNNING)
			good = 0;
		if (su_display_pick(&st, SU_RUN_NONE) != shown[i])
			good = 0;
		if (su_display_pick(&st, SU_RUN_STOPPED) != shown[i])
			good = 0;
	}
	ok(good, "su_display_pick maps the states and the run wins");
	ok(strcmp(su_display_icon(SU_SHOW_RUNNING), "slack-update-running") == 0 &&
		strcmp(su_display_icon(SU_SHOW_AVAILABLE), "slack-update-available") == 0 &&
		strcmp(su_display_icon(SU_SHOW_FAILED), "slack-update-failed") == 0 &&
		strcmp(su_display_icon(SU_SHOW_NONE), "slack-update-none") == 0 &&
		strcmp(su_display_icon(SU_SHOW_UNKNOWN), "slack-update-unknown") == 0,
		"su_display_icon gives the five names");
}

static time_t utc(int y, int mo, int d, int h, int mi)
{
	struct tm t;

	memset(&t, 0, sizeof(t));
	t.tm_year = y - 1900;
	t.tm_mon = mo - 1;
	t.tm_mday = d;
	t.tm_hour = h;
	t.tm_min = mi;
	return timegm(&t);
}

static void line_is(enum su_display d, const struct su_status *st, const char *want)
{
	char buf[128];
	time_t now = utc(2026, 11, 18, 16, 0);

	su_status_line(d, st, now, buf, sizeof(buf));
	if (strcmp(buf, want) != 0)
		printf("# got '%s'\n", buf);
	ok(strcmp(buf, want) == 0, want);
}

static void test_line(void)
{
	struct su_status st = { SU_CHECK_AVAILABLE, 0, 0 };
	char small[8];

	setenv("TZ", "UTC", 1);
	tzset();
	st.checked = utc(2026, 11, 18, 16, 40);
	line_is(SU_SHOW_AVAILABLE, &st, "Updates available - checked 16:40");
	st.checked = utc(2026, 11, 17, 16, 40);
	line_is(SU_SHOW_AVAILABLE, &st, "Updates available - checked 2026-11-17 16:40");
	st.checked = utc(2026, 11, 19, 16, 40);
	line_is(SU_SHOW_AVAILABLE, &st, "Updates available - checked 2026-11-19 16:40");
	st.checked = utc(2026, 11, 18, 16, 40);
	line_is(SU_SHOW_NONE, &st, "No new updates - checked 16:40");
	st.failing_since = utc(2026, 11, 17, 10, 0);
	line_is(SU_SHOW_FAILED, &st, "Update check failing since 2026-11-17 10:00");
	line_is(SU_SHOW_UNKNOWN, &st, "No check result yet");
	line_is(SU_SHOW_RUNNING, &st, "Update in progress");
	su_status_line(SU_SHOW_RUNNING, &st, 0, small, sizeof(small));
	ok(strcmp(small, "Update ") == 0, "a short buffer is cut and terminated");
}

int main(void)
{
	char tmpl[] = "/tmp/su-state-test.XXXXXX";
	char cmd[300];

	if (mkdtemp(tmpl) == NULL) {
		perror("mkdtemp");
		return 1;
	}
	snprintf(dir, sizeof(dir), "%s", tmpl);
	test_status();
	test_run();
	test_user_run();
	test_probe();
	test_display();
	test_line();
	snprintf(cmd, sizeof(cmd), "rm -rf '%s'", dir);
	if (system(cmd) != 0)
		perror("rm");
	printf("1..%d\n", n_tests);
	return n_failed != 0;
}
