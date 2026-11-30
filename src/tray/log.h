/*
 * slack-update-tray - the log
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

#ifndef SU_LOG_H
#define SU_LOG_H

/* $XDG_STATE_HOME/slack-update, else $HOME/.local/state/slack-update, else
 * NULL. Free with g_free. */
char *su_state_dir(void);

/* Add one line to the log (timestamp, tab, text) and write it to standard
 * error with the prefix "slack-update-tray: ". The log is cut to its last
 * 1000 lines when it passes 1100. A log that cannot be written gives a
 * warning on standard error and nothing else. */
void su_log(const char *fmt, ...);

/* For tests: use this file as the log; NULL goes back to the default,
 * <state directory>/tray.log. */
void su_log_set_path(const char *path);

#endif
