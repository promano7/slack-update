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

#include "menu.h"

#include <libdbusmenu-glib/menuitem.h>
#include <libdbusmenu-glib/server.h>

#define N_ITEMS 3

struct su_menu {
	DbusmenuServer *server;
	DbusmenuMenuitem *root;
	DbusmenuMenuitem *line;
	DbusmenuMenuitem *items[N_ITEMS];   /* by enum su_menu_item */
	su_menu_cb cb;
	void *data;
};

static void on_activated(DbusmenuMenuitem *mi, guint timestamp, gpointer data)
{
	struct su_menu *m = data;
	int i;

	(void)timestamp;
	for (i = 0; i < N_ITEMS; i++)
		if (m->items[i] == mi && m->cb != NULL)
			m->cb((enum su_menu_item)i, m->data);
}

static DbusmenuMenuitem *add(struct su_menu *m, const char *label)
{
	DbusmenuMenuitem *mi = dbusmenu_menuitem_new();

	dbusmenu_menuitem_property_set(mi, DBUSMENU_MENUITEM_PROP_LABEL, label);
	dbusmenu_menuitem_child_append(m->root, mi);
	g_signal_connect(mi, DBUSMENU_MENUITEM_SIGNAL_ITEM_ACTIVATED,
		G_CALLBACK(on_activated), m);
	g_object_unref(mi);   /* the root holds it */
	return mi;
}

struct su_menu *su_menu_new(const char *path, su_menu_cb cb, void *data)
{
	struct su_menu *m = g_new0(struct su_menu, 1);

	m->cb = cb;
	m->data = data;
	m->server = dbusmenu_server_new(path);
	m->root = dbusmenu_menuitem_new();
	m->line = add(m, "");
	dbusmenu_menuitem_property_set_bool(m->line,
		DBUSMENU_MENUITEM_PROP_ENABLED, FALSE);
	m->items[SU_MENU_CHECK] = add(m, "Check now");
	m->items[SU_MENU_STATUS] = add(m, "Show status");
	m->items[SU_MENU_UPDATE] = add(m, "Update");
	dbusmenu_server_set_root(m->server, m->root);
	return m;
}

void su_menu_set_line(struct su_menu *m, const char *line)
{
	dbusmenu_menuitem_property_set(m->line, DBUSMENU_MENUITEM_PROP_LABEL,
		line);
}

void su_menu_set_enabled(struct su_menu *m, enum su_menu_item item, int on)
{
	dbusmenu_menuitem_property_set_bool(m->items[item],
		DBUSMENU_MENUITEM_PROP_ENABLED, on ? TRUE : FALSE);
}

void su_menu_set_update_label(struct su_menu *m, int run_going)
{
	dbusmenu_menuitem_property_set(m->items[SU_MENU_UPDATE],
		DBUSMENU_MENUITEM_PROP_LABEL,
		run_going ? "Show the running update" : "Update");
}
