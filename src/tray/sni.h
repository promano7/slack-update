/*
 * slack-update-tray - the StatusNotifierItem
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

#ifndef SU_SNI_H
#define SU_SNI_H

#include <gio/gio.h>

struct su_sni;

/* Export the item (org.kde.StatusNotifierItem) on BUS at
 * /org/ayatana/NotificationItem/slack_update, with its menu at MENU_PATH.
 * NULL, with a log line, when it cannot be exported. */
struct su_sni *su_sni_new(GDBusConnection *bus, const char *menu_path);

/* Set the icon name and the line of the tooltip. NewIcon is emitted when the
 * icon changed, NewToolTip when the icon or the line changed; nothing when
 * neither did. */
void su_sni_set(struct su_sni *s, const char *icon_name, const char *line);

/* Called with the answer of a registration: 1 registered, 0 not. */
typedef void (*su_sni_registered_fn)(int ok, void *data);

/* Call RegisterStatusNotifierItem of org.kde.StatusNotifierWatcher with the
 * object path of the item (the watcher takes the bus name from the sender),
 * without waiting: the item keeps answering the host meanwhile. The answer
 * is logged: "registered with the tray host", or "cannot register with the
 * tray host: <error>"; then DONE is called with it and DATA. */
void su_sni_register(struct su_sni *s, su_sni_registered_fn done, void *data);

#endif
