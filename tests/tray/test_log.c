/*
 * tests of the log of the tray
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

#include "../../src/tray/log.h"

#include <dirent.h>
#include <glib.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static int n_tests, n_failed;
static char dir[256];
static char path[512];
static char errfile[512];
static int saved_err;

static void ok(int cond, const char *text)
{
	n_tests++;
	if (!cond)
		n_failed++;
	printf("%s %d - %s\n", cond ? "ok" : "not ok", n_tests, text);
}

static void err_capture(void)
{
	fflush(stderr);
	saved_err = dup(2);
	if (freopen(errfile, "w", stderr) == NULL)
		exit(1);
}

static void err_release(void)
{
	fflush(stderr);
	dup2(saved_err, 2);
	close(saved_err);
	clearerr(stderr);
}

static char *slurp(const char *file, long *len)
{
	FILE *f = fopen(file, "rb");
	char *buf;

	if (f == NULL) {
		*len = 0;
		return strdup("");
	}
	fseek(f, 0, SEEK_END);
	*len = ftell(f);
	fseek(f, 0, SEEK_SET);
	buf = malloc(*len + 1);
	if (fread(buf, 1, *len, f) != (size_t)*len)
		exit(1);
	buf[*len] = '\0';
	fclose(f);
	return buf;
}

static int count_lines(const char *file)
{
	long len, i;
	int n = 0;
	char *buf = slurp(file, &len);

	for (i = 0; i < len; i++)
		if (buf[i] == '\n')
			n++;
	free(buf);
	return n;
}

static void fill(const char *file, int n)
{
	FILE *f = fopen(file, "w");
	int i;

	if (f == NULL)
		exit(1);
	for (i = 1; i <= n; i++)
		fprintf(f, "2026-01-01T00:00:00\told %d\n", i);
	fclose(f);
}

static int has_tmp(const char *d)
{
	DIR *dp = opendir(d);
	struct dirent *e;
	int found = 0;

	if (dp == NULL)
		return 0;
	while ((e = readdir(dp)) != NULL)
		if (strncmp(e->d_name, "tray.log.tmp.", 13) == 0)
			found = 1;
	closedir(dp);
	return found;
}

static int is_stamp(const char *s)
{
	int i;
	static const char *pat = "dddd-dd-ddTdd:dd:dd";

	for (i = 0; pat[i]; i++) {
		if (pat[i] == 'd' ? (s[i] < '0' || s[i] > '9') : s[i] != pat[i])
			return 0;
	}
	return s[19] == '\t';
}

int main(void)
{
	char tmpl[] = "/tmp/test-log-XXXXXX";
	char *buf, *state, *last;
	long len;
	struct stat st;
	char cmd[600];

	if (mkdtemp(tmpl) == NULL)
		return 1;
	snprintf(dir, sizeof(dir), "%s", tmpl);
	snprintf(path, sizeof(path), "%s/tray.log", dir);
	snprintf(errfile, sizeof(errfile), "%s/stderr", dir);
	printf("TAP version 13\n");

	/* the state directory */
	setenv("XDG_STATE_HOME", "/xdg/state", 1);
	state = su_state_dir();
	ok(state != NULL && strcmp(state, "/xdg/state/slack-update") == 0,
	   "the state directory follows XDG_STATE_HOME");
	g_free(state);
	setenv("HOME", "/home/someone", 1);
	setenv("XDG_STATE_HOME", "relative/state", 1);
	state = su_state_dir();
	ok(state != NULL && strcmp(state, "/home/someone/.local/state/slack-update") == 0,
	   "a relative XDG_STATE_HOME is ignored");
	g_free(state);
	setenv("XDG_STATE_HOME", "", 1);
	state = su_state_dir();
	ok(state != NULL && strcmp(state, "/home/someone/.local/state/slack-update") == 0,
	   "an empty XDG_STATE_HOME is ignored");
	g_free(state);
	unsetenv("XDG_STATE_HOME");
	state = su_state_dir();
	ok(state != NULL && strcmp(state, "/home/someone/.local/state/slack-update") == 0,
	   "the state directory defaults to $HOME/.local/state/slack-update");
	g_free(state);
	unsetenv("HOME");
	state = su_state_dir();
	ok(state == NULL, "no state directory without XDG_STATE_HOME and HOME");

	/* one line */
	su_log_set_path(path);
	err_capture();
	su_log("hello %d", 42);
	err_release();
	buf = slurp(path, &len);
	ok(len > 20 && is_stamp(buf) && strcmp(buf + 20, "hello 42\n") == 0 &&
	   strlen(buf) == (size_t)len,
	   "a line is a timestamp, a tab, the text and a newline");
	free(buf);
	buf = slurp(errfile, &len);
	ok(strcmp(buf, "slack-update-tray: hello 42\n") == 0,
	   "the line is also written to standard error with the prefix");
	free(buf);

	/* 1099 lines and one more stay 1100 */
	fill(path, 1099);
	err_capture();
	su_log("new");
	err_release();
	ok(count_lines(path) == 1100, "1099 lines plus one stay 1100");

	/* 1100 lines and one more become 1000 */
	fill(path, 1100);
	err_capture();
	su_log("newest");
	err_release();
	ok(count_lines(path) == 1000, "1100 lines plus one are cut to 1000");

	/* 1101 lines and one more become 1000 */
	fill(path, 1101);
	err_capture();
	su_log("newest");
	err_release();
	ok(count_lines(path) == 1000, "1101 lines plus one are cut to 1000");
	buf = slurp(path, &len);
	last = strrchr(buf, '\n');
	if (last != NULL) {
		*last = '\0';
		last = strrchr(buf, '\n');
		last = last ? last + 1 : buf;
	}
	ok(last != NULL && strstr(last, "\tnewest") != NULL,
	   "the newest line is last after the cut");
	ok(strstr(buf, "\told 103\n") != NULL && strstr(buf, "\told 102\n") == NULL,
	   "the cut keeps the last lines");
	free(buf);
	ok(!has_tmp(dir), "no temporary file is left after a cut");

	/* a path in a missing directory */
	snprintf(cmd, sizeof(cmd), "%s/missing/tray.log", dir);
	su_log_set_path(cmd);
	err_capture();
	su_log("lost");
	err_release();
	buf = slurp(errfile, &len);
	ok(strstr(buf, "slack-update-tray: lost\n") != NULL &&
	   strstr(buf, "slack-update-tray: warning: cannot write the log") != NULL,
	   "a log that cannot be written gives a warning on standard error");
	free(buf);
	snprintf(cmd, sizeof(cmd), "%s/missing", dir);
	ok(stat(cmd, &st) != 0, "no directory is created for a set path");

	/* the default path creates the state directory with mode 700 */
	su_log_set_path(NULL);
	snprintf(cmd, sizeof(cmd), "%s/xdg", dir);
	setenv("XDG_STATE_HOME", cmd, 1);
	err_capture();
	su_log("default");
	err_release();
	snprintf(cmd, sizeof(cmd), "%s/xdg/slack-update", dir);
	ok(stat(cmd, &st) == 0 && (st.st_mode & 0777) == 0700,
	   "the default state directory is created with mode 700");
	snprintf(cmd, sizeof(cmd), "%s/xdg/slack-update/tray.log", dir);
	buf = slurp(cmd, &len);
	ok(strstr(buf, "\tdefault\n") != NULL, "the default log is tray.log in the state directory");
	free(buf);

	printf("1..%d\n", n_tests);
	snprintf(cmd, sizeof(cmd), "rm -rf '%s'", dir);
	if (system(cmd) != 0)
		return 1;
	return n_failed ? 1 : 0;
}
