/*
 * slack-update-tray - the log
 *
 * Copyright (C) 2026 promano7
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

#include "log.h"

#include <errno.h>
#include <glib.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#define LOG_KEEP 1000
/* A log of 1100 lines gets one more and stays; one that already had more than
 * 1100 lines is cut to its last 1000 once the new line is in. */
#define LOG_MAX 1101

static char *log_path;

char *su_state_dir(void)
{
	const char *xdg = getenv("XDG_STATE_HOME");
	const char *home = getenv("HOME");

	if (xdg != NULL && xdg[0] != '\0')
		return g_strdup_printf("%s/slack-update", xdg);
	if (home != NULL && home[0] != '\0')
		return g_strdup_printf("%s/.local/state/slack-update", home);
	return NULL;
}

void su_log_set_path(const char *path)
{
	g_free(log_path);
	log_path = path != NULL ? g_strdup(path) : NULL;
}

static void warn(const char *what, const char *file)
{
	fprintf(stderr, "slack-update-tray: warning: cannot %s %s\n", what, file);
}

/* Cut the log to its last LOG_KEEP lines when it has more than LOG_MAX
 * lines. */
static void cut(const char *file)
{
	FILE *f = fopen(file, "rb");
	char *buf, *p, *tmp;
	long len, n = 0, i;
	FILE *out;
	int ok;

	if (f == NULL)
		return;
	fseek(f, 0, SEEK_END);
	len = ftell(f);
	fseek(f, 0, SEEK_SET);
	buf = len > 0 ? malloc(len) : NULL;
	if (buf == NULL || fread(buf, 1, len, f) != (size_t)len) {
		free(buf);
		fclose(f);
		return;
	}
	fclose(f);
	for (i = 0; i < len; i++)
		if (buf[i] == '\n')
			n++;
	if (n <= LOG_MAX) {
		free(buf);
		return;
	}
	p = buf;
	for (i = 0; i < n - LOG_KEEP; i++)
		p = memchr(p, '\n', buf + len - p) + 1;
	tmp = g_strdup_printf("%s.tmp.%ld", file, (long)getpid());
	out = fopen(tmp, "wb");
	ok = out != NULL && fwrite(p, 1, buf + len - p, out) == (size_t)(buf + len - p);
	if (out != NULL && fclose(out) != 0)
		ok = 0;
	if (!ok || rename(tmp, file) != 0) {
		unlink(tmp);
		warn("cut the log", file);
	}
	g_free(tmp);
	free(buf);
}

void su_log(const char *fmt, ...)
{
	va_list ap;
	char *text, *file, stamp[32];
	time_t now = time(NULL);
	struct tm tm;
	FILE *f;

	va_start(ap, fmt);
	text = g_strdup_vprintf(fmt, ap);
	va_end(ap);
	fprintf(stderr, "slack-update-tray: %s\n", text);

	if (log_path != NULL) {
		file = g_strdup(log_path);
	} else {
		char *dir = su_state_dir();

		if (dir == NULL) {
			warn("write", "the log: no state directory");
			g_free(text);
			return;
		}
		if (mkdir(dir, 0700) != 0 && errno != EEXIST) {
			/* the parents of the default directory may be missing */
			char *parent = g_path_get_dirname(dir);

			g_mkdir_with_parents(parent, 0700);
			g_free(parent);
			mkdir(dir, 0700);
		}
		file = g_strdup_printf("%s/tray.log", dir);
		g_free(dir);
	}

	if (localtime_r(&now, &tm) == NULL ||
	    strftime(stamp, sizeof(stamp), "%Y-%m-%dT%H:%M:%S", &tm) == 0)
		snprintf(stamp, sizeof(stamp), "%lld", (long long)now);
	f = fopen(file, "a");
	if (f == NULL || fprintf(f, "%s\t%s\n", stamp, text) < 0) {
		if (f != NULL)
			fclose(f);
		warn("write the log", file);
	} else if (fclose(f) != 0) {
		warn("write the log", file);
	} else {
		cut(file);
	}
	g_free(file);
	g_free(text);
}
