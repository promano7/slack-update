/*
 * slack-update-tray - the status file and the run state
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

#include "state.h"

#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <unistd.h>

#define MAXKEYS 16

struct kv {
	char *key;
	char *value;
};

struct kvs {
	struct kv item[MAXKEYS];
	int n;
};

static void kvs_free(struct kvs *k)
{
	int i;

	for (i = 0; i < k->n; i++) {
		free(k->item[i].key);
		free(k->item[i].value);
	}
	k->n = 0;
}

static const char *kvs_get(const struct kvs *k, const char *key)
{
	int i;

	for (i = 0; i < k->n; i++)
		if (strcmp(k->item[i].key, key) == 0)
			return k->item[i].value;
	return NULL;
}

static int key_char(char c, int digits)
{
	return (c >= 'a' && c <= 'z') || c == '_' || (digits && c >= '0' && c <= '9');
}

/* Parse FILE into K. Returns 0, or -1 for a file that is not a regular
 * readable file, has a line with a carriage return or without a valid
 * "key=value" shape, or repeats a key. Keys that are not in WANTED are
 * checked but not kept. A final line without a newline counts. */
static int kvs_parse(const char *path, const char *const *wanted, int digits, struct kvs *k)
{
	struct stat sb;
	FILE *f;
	char *line = NULL;
	size_t cap = 0;
	ssize_t len;
	int rc = 0;
	char **seen = NULL;
	int nseen = 0, i;

	k->n = 0;
	if (stat(path, &sb) != 0 || !S_ISREG(sb.st_mode))
		return -1;
	f = fopen(path, "r");
	if (f == NULL)
		return -1;
	while (rc == 0 && (len = getline(&line, &cap, f)) >= 0) {
		size_t i2, o = 0, eq;
		char *key, *value;
		int w;

		/* Like bash's read, drop NUL bytes and the newline. */
		for (i2 = 0; i2 < (size_t)len; i2++)
			if (line[i2] != '\0')
				line[o++] = line[i2];
		if (o > 0 && line[o - 1] == '\n')
			o--;
		line[o] = '\0';
		if (memchr(line, '\r', o) != NULL) {
			rc = -1;
			break;
		}
		for (eq = 0; eq < o && key_char(line[eq], digits); eq++)
			;
		if (eq == 0 || eq >= o || line[eq] != '=') {
			rc = -1;
			break;
		}
		key = strndup(line, eq);
		value = strdup(line + eq + 1);
		if (key == NULL || value == NULL) {
			free(key);
			free(value);
			rc = -1;
			break;
		}
		for (i = 0; i < nseen; i++)
			if (strcmp(seen[i], key) == 0)
				rc = -1;
		if (rc == 0) {
			char **grown = realloc(seen, (size_t)(nseen + 1) * sizeof(*seen));

			if (grown == NULL) {
				rc = -1;
			} else {
				seen = grown;
				seen[nseen++] = strdup(key);
				if (seen[nseen - 1] == NULL) {
					nseen--;
					rc = -1;
				}
			}
		}
		for (w = 0; rc == 0 && wanted[w] != NULL; w++) {
			if (strcmp(wanted[w], key) == 0 && k->n < MAXKEYS) {
				k->item[k->n].key = key;
				k->item[k->n].value = value;
				k->n++;
				key = value = NULL;
				break;
			}
		}
		free(key);
		free(value);
	}
	for (i = 0; i < nseen; i++)
		free(seen[i]);
	free(seen);
	free(line);
	fclose(f);
	if (rc != 0)
		kvs_free(k);
	return rc;
}

/* ^(0|[1-9][0-9]{0,17})$ */
static int number(const char *s, long long *out)
{
	size_t n = strlen(s), i;
	long long v = 0;

	if (n == 0 || n > 18 || (s[0] == '0' && n > 1))
		return 0;
	for (i = 0; i < n; i++) {
		if (s[i] < '0' || s[i] > '9')
			return 0;
		v = v * 10 + (s[i] - '0');
	}
	*out = v;
	return 1;
}

int su_status_read(const char *path, struct su_status *out)
{
	static const char *const wanted[] = { "format", "state", "reason", "detail", "checked",
		"succeeded", "failures", "failing_since", "notified", NULL };
	struct kvs k;
	const char *v[9], *state, *reason, *notified;
	long long checked, succeeded, failures, since = 0;
	int i, ok = 0;

	out->state = SU_CHECK_UNKNOWN;
	out->checked = 0;
	out->failing_since = 0;
	if (kvs_parse(path, wanted, 0, &k) != 0)
		return -1;
	for (i = 0; i < 9; i++) {
		v[i] = kvs_get(&k, wanted[i]);
		if (v[i] == NULL)
			goto out;
	}
	state = v[1];
	reason = v[2];
	notified = v[8];
	if (strcmp(v[0], "1") != 0)
		goto out;
	if (strcmp(state, "no-new-updates") == 0 || strcmp(state, "updates-available") == 0) {
		if (reason[0] != '\0')
			goto out;
	} else if (strcmp(state, "check-failed") == 0) {
		static const char *const reasons[] = { "slackpkg-running", "stale-lock",
			"config-outdated", "no-mirror", "several-mirrors", "mirror-unreachable",
			"timeout", "no-slackpkg", "unrecognised", "update-needed", "flatpak-failed",
			"flatpak-timeout", "sbo-failed", "sbo-timeout", "csb-failed", "csb-timeout", NULL };
		int found = 0;

		for (i = 0; reasons[i] != NULL; i++)
			if (strcmp(reasons[i], reason) == 0)
				found = 1;
		if (!found)
			goto out;
	} else {
		goto out;
	}
	if (!number(v[4], &checked) || !number(v[5], &succeeded) || !number(v[6], &failures))
		goto out;
	if (failures == 0) {
		if (v[7][0] != '\0')
			goto out;
	} else if (!number(v[7], &since)) {
		goto out;
	}
	if (strcmp(notified, "none") != 0 && strcmp(notified, "updates-available") != 0 &&
	    strcmp(notified, "check-failed") != 0)
		goto out;
	out->state = strcmp(state, "no-new-updates") == 0 ? SU_CHECK_NONE
		: strcmp(state, "updates-available") == 0 ? SU_CHECK_AVAILABLE : SU_CHECK_FAILED;
	out->checked = checked;
	out->failing_since = since;
	ok = 1;
out:
	kvs_free(&k);
	return ok ? 0 : -1;
}

int su_lock_probe(const char *lock_path)
{
	int fd = open(lock_path, O_RDONLY | O_CLOEXEC);
	int held = 0;

	if (fd < 0)
		return errno == ENOENT ? 0 : 1;
	if (flock(fd, LOCK_SH | LOCK_NB) != 0)
		held = 1;
	else
		flock(fd, LOCK_UN);
	close(fd);
	return held;
}

enum su_run su_run_read(const char *run_dir, su_lock_probe_fn probe)
{
	static const char *const wanted[] = { "format", "state", NULL };
	struct kvs k;
	char *path;
	size_t n;
	const char *format, *state;
	int in_progress;
	enum su_run r = SU_RUN_NONE;

	n = strlen(run_dir) + sizeof("/run-state");
	path = malloc(n + 4);
	if (path == NULL)
		return SU_RUN_NONE;
	snprintf(path, n, "%s/run-state", run_dir);
	if (kvs_parse(path, wanted, 1, &k) != 0) {
		free(path);
		return SU_RUN_NONE;
	}
	format = kvs_get(&k, "format");
	state = kvs_get(&k, "state");
	in_progress = format != NULL && state != NULL && strcmp(format, "1") == 0 &&
		strcmp(state, "in-progress") == 0;
	kvs_free(&k);
	if (in_progress) {
		snprintf(path, n + 4, "%s/run.lock", run_dir);
		r = probe(path) ? SU_RUN_GOING : SU_RUN_STOPPED;
	}
	free(path);
	return r;
}

int su_user_run_going(const char *state_dir, su_lock_probe_fn probe)
{
	struct stat sb;
	char *path;
	size_t n;
	int going = 0;

	n = strlen(state_dir) + sizeof("/upgrade-exit");
	path = malloc(n);
	if (path == NULL)
		return 0;
	snprintf(path, n, "%s/upgrade-exit", state_dir);
	if (lstat(path, &sb) != 0 && errno == ENOENT) {
		snprintf(path, n, "%s/upgrade.lock", state_dir);
		going = probe(path);
	}
	free(path);
	return going;
}

enum su_display su_display_pick(const struct su_status *st, enum su_run run)
{
	if (run == SU_RUN_GOING)
		return SU_SHOW_RUNNING;
	switch (st->state) {
	case SU_CHECK_AVAILABLE:
		return SU_SHOW_AVAILABLE;
	case SU_CHECK_FAILED:
		return SU_SHOW_FAILED;
	case SU_CHECK_NONE:
		return SU_SHOW_NONE;
	default:
		return SU_SHOW_UNKNOWN;
	}
}

const char *su_display_icon(enum su_display d)
{
	switch (d) {
	case SU_SHOW_RUNNING:
		return "slack-update-running";
	case SU_SHOW_AVAILABLE:
		return "slack-update-available";
	case SU_SHOW_FAILED:
		return "slack-update-failed";
	case SU_SHOW_NONE:
		return "slack-update-none";
	default:
		return "slack-update-unknown";
	}
}

static void when(time_t t, time_t now, int always_date, char *out, size_t len)
{
	struct tm a, b;
	int same;

	if (localtime_r(&t, &a) == NULL || localtime_r(&now, &b) == NULL) {
		snprintf(out, len, "unknown time");
		return;
	}
	same = a.tm_year == b.tm_year && a.tm_yday == b.tm_yday;
	if (same && !always_date)
		strftime(out, len, "%H:%M", &a);
	else
		strftime(out, len, "%Y-%m-%d %H:%M", &a);
}

void su_status_line(enum su_display d, const struct su_status *st, time_t now, char *buf, size_t len)
{
	char w[64];

	switch (d) {
	case SU_SHOW_RUNNING:
		snprintf(buf, len, "Update in progress");
		break;
	case SU_SHOW_AVAILABLE:
	case SU_SHOW_NONE:
		when((time_t)st->checked, now, 0, w, sizeof(w));
		snprintf(buf, len, "%s - checked %s",
			d == SU_SHOW_AVAILABLE ? "Updates available" : "No new updates", w);
		break;
	case SU_SHOW_FAILED:
		if (st->failing_since > 0) {
			when((time_t)st->failing_since, now, 1, w, sizeof(w));
			snprintf(buf, len, "Update check failing since %s", w);
		} else {
			snprintf(buf, len, "Update check failed");
		}
		break;
	default:
		snprintf(buf, len, "No check result yet");
		break;
	}
}
