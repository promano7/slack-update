/*
 * slack-update-tray - the menu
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

#ifndef SU_MENU_H
#define SU_MENU_H

struct su_menu;

enum su_menu_item { SU_MENU_CHECK, SU_MENU_STATUS, SU_MENU_UPDATE };

/* Called when an entry is chosen. */
typedef void (*su_menu_cb)(enum su_menu_item item, void *data);

/* Export the menu (com.canonical.dbusmenu) at PATH on the shared session bus
 * connection: the status line, a disabled label, then "Check now", "Show
 * status" and "Update". */
struct su_menu *su_menu_new(const char *path, su_menu_cb cb, void *data);

/* The text of the status line, the first entry. */
void su_menu_set_line(struct su_menu *m, const char *line);

void su_menu_set_enabled(struct su_menu *m, enum su_menu_item item, int on);

/* "Update" when RUN_GOING is 0, "Show the running update" otherwise. */
void su_menu_set_update_label(struct su_menu *m, int run_going);

#endif
