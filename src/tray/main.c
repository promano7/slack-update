/*
 * slack-update-tray - tray icon of slack-update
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

#include "log.h"
#include "menu.h"
#include "sni.h"

#include <gio/gio.h>
#include <glib-unix.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#ifndef SU_VERSION
#define SU_VERSION "unknown"
#endif

#define WATCHER_NAME "org.kde.StatusNotifierWatcher"
#define WATCHER_PATH "/StatusNotifierWatcher"
#define MENU_PATH "/MenuBar"

/*
 * A temporary start, for trying the item on the desktops: the item and the
 * menu with a fixed state, registered whenever a watcher with a host is on
 * the bus, until SIGTERM or SIGINT. The well-known name, the wait for a host
 * and the state files come later.
 */

struct tray {
	GMainLoop *loop;
	GDBusConnection *bus;
	struct su_sni *sni;
	int registered;   /* asked the watcher now on the bus to register */
};

/* Register once per appearance of the watcher. The answer is only logged:
 * a failed registration is tried again when the watcher comes back. */
static void try_register(struct tray *t)
{
	if (t->registered)
		return;
	t->registered = 1;
	su_sni_register(t->sni);
}

static void on_host_property(GObject *source, GAsyncResult *res, gpointer data)
{
	struct tray *t = data;
	GError *error = NULL;
	GVariant *reply, *value;

	reply = g_dbus_connection_call_finish(G_DBUS_CONNECTION(source), res,
		&error);
	if (reply == NULL) {
		su_log("cannot read IsStatusNotifierHostRegistered: %s",
			error->message);
		g_error_free(error);
		return;
	}
	g_variant_get(reply, "(v)", &value);
	if (g_variant_is_of_type(value, G_VARIANT_TYPE_BOOLEAN)
			&& g_variant_get_boolean(value))
		try_register(t);
	else
		su_log("the watcher has no tray host yet; waiting for one");
	g_variant_unref(value);
	g_variant_unref(reply);
}

static void on_watcher_appeared(GDBusConnection *bus, const char *name,
	const char *owner, gpointer data)
{
	(void)name; (void)owner;
	g_dbus_connection_call(bus, WATCHER_NAME, WATCHER_PATH,
		"org.freedesktop.DBus.Properties", "Get",
		g_variant_new("(ss)", WATCHER_NAME,
			"IsStatusNotifierHostRegistered"),
		G_VARIANT_TYPE("(v)"), G_DBUS_CALL_FLAGS_NONE, -1, NULL,
		on_host_property, data);
}

static void on_watcher_vanished(GDBusConnection *bus, const char *name,
	gpointer data)
{
	struct tray *t = data;

	(void)bus; (void)name;
	if (t->registered)
		su_log("the tray host left the session bus");
	t->registered = 0;
}

static void on_host_registered(GDBusConnection *bus, const char *sender,
	const char *path, const char *iface, const char *signal,
	GVariant *params, gpointer data)
{
	(void)bus; (void)sender; (void)path; (void)iface; (void)signal;
	(void)params;
	try_register(data);
}

static void on_menu(enum su_menu_item item, void *data)
{
	static const char *const names[] = { "Check now", "Show status", "Update" };

	(void)data;
	su_log("menu entry chosen: %s", names[item]);
}

static gboolean on_quit_signal(gpointer data)
{
	struct tray *t = data;

	g_main_loop_quit(t->loop);
	return G_SOURCE_REMOVE;
}

static int run(void)
{
	struct tray t = { 0 };
	struct su_menu *menu;
	GError *error = NULL;
	const char *line = "No check result yet";

	t.bus = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, &error);
	if (t.bus == NULL) {
		fprintf(stderr, "slack-update-tray: no session bus: %s\n",
			error->message);
		g_error_free(error);
		return 2;
	}
	/* libdbusmenu-glib exports the menu on the same shared connection. */
	menu = su_menu_new(MENU_PATH, on_menu, &t);
	su_menu_set_line(menu, line);
	t.sni = su_sni_new(t.bus, MENU_PATH);
	if (t.sni == NULL)
		return 2;
	su_sni_set(t.sni, "slack-update-unknown", line);

	t.loop = g_main_loop_new(NULL, FALSE);
	g_unix_signal_add(SIGTERM, on_quit_signal, &t);
	g_unix_signal_add(SIGINT, on_quit_signal, &t);
	g_dbus_connection_signal_subscribe(t.bus, WATCHER_NAME, WATCHER_NAME,
		"StatusNotifierHostRegistered", WATCHER_PATH, NULL,
		G_DBUS_SIGNAL_FLAGS_NONE, on_host_registered, &t, NULL);
	g_bus_watch_name_on_connection(t.bus, WATCHER_NAME,
		G_BUS_NAME_WATCHER_FLAGS_NONE, on_watcher_appeared,
		on_watcher_vanished, &t, NULL);
	g_main_loop_run(t.loop);
	return 0;
}

int main(int argc, char **argv)
{
	if (argc == 2 && strcmp(argv[1], "--version") == 0) {
		printf("slack-update-tray %s\n", SU_VERSION);
		return 0;
	}
	if (argc != 1) {
		fprintf(stderr, "usage: slack-update-tray [--version]\n");
		return 64;
	}
	if (geteuid() == 0) {
		fprintf(stderr, "slack-update-tray: the tray never runs as root\n");
		return 2;
	}
	return run();
}
