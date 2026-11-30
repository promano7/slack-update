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

#ifndef SU_STATE_H
#define SU_STATE_H

#include <stddef.h>
#include <time.h>

enum su_check { SU_CHECK_UNKNOWN, SU_CHECK_NONE, SU_CHECK_AVAILABLE, SU_CHECK_FAILED };

struct su_status {
	enum su_check state;
	long long checked;        /* 0 when unknown */
	long long failing_since;  /* 0 when empty */
};

/* Read the status file; 0 when valid, -1 (state unknown) otherwise. */
int su_status_read(const char *path, struct su_status *out);

enum su_run { SU_RUN_NONE, SU_RUN_GOING, SU_RUN_STOPPED };
typedef int (*su_lock_probe_fn)(const char *lock_path);   /* 1 held, 0 free */

/* 1 when the lock is held or cannot be told, 0 when free or missing. */
int su_lock_probe(const char *lock_path);

/* Read RUN_DIR/run-state; the lock RUN_DIR/run.lock is probed only when the
 * state is in-progress. */
enum su_run su_run_read(const char *run_dir, su_lock_probe_fn probe);

/* 1 when the user's own run is going on in its tmux session: STATE_DIR/
 * upgrade-exit does not exist and STATE_DIR/upgrade.lock is held. The lock
 * is not probed when upgrade-exit exists. */
int su_user_run_going(const char *state_dir, su_lock_probe_fn probe);

enum su_display { SU_SHOW_RUNNING, SU_SHOW_AVAILABLE, SU_SHOW_FAILED, SU_SHOW_NONE, SU_SHOW_UNKNOWN };
enum su_display su_display_pick(const struct su_status *st, enum su_run run);
const char *su_display_icon(enum su_display d);
void su_status_line(enum su_display d, const struct su_status *st, time_t now, char *buf, size_t len);

#endif
