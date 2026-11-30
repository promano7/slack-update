/*
 * slack-update-tray - the terminal that runs the update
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

#ifndef SU_TERMINAL_H
#define SU_TERMINAL_H

/* Gives the value of a GSettings key as a new string (free with g_free), or
 * NULL when the schema or the key is missing. */
typedef char *(*su_gsettings_get_fn)(const char *schema, const char *key);

/* The real reader. A schema that is not installed gives NULL. */
char *su_gsettings_get(const char *schema, const char *key);

/* The argv that runs CMD (NULL-terminated) in the terminal of the desktop
 * (the value of XDG_CURRENT_DESKTOP, may be NULL). Free with g_strfreev.
 * When it fell back to "xterm -e", *why (if not NULL) gets a static reason;
 * otherwise it gets NULL. */
char **su_terminal_argv(const char *desktop, su_gsettings_get_fn get,
			char *const *cmd, const char **why);

/* Start CMD in the terminal of the current desktop, from
 * XDG_CURRENT_DESKTOP, falling back to "xterm -e". Returns 0 when a process
 * was started and -1 when neither the terminal nor xterm could be started.
 * The exit code of the terminal is never used. Every reason is logged. */
int su_terminal_launch(char *const *cmd);

#endif
