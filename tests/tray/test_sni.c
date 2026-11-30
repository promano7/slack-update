/*
 * Tests for sni.c and menu.c, on a session bus of their own.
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

#define _POSIX_C_SOURCE 200809L

#include "../../src/tray/log.h"
#include "../../src/tray/menu.h"
#include "../../src/tray/sni.h"

#include <fcntl.h>
#include <gio/gio.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

/* The object path of appindicator items, which xapp-sn-watcher needs to open
 * the menu on a left click. */
#define ITEM_PATH "/org/ayatana/NotificationItem/slack_update"

static int n_tests, n_failed;

static void ok(int cond, const char *text)
{
	n_tests++;
	if (!cond)
		n_failed++;
	printf("%s %d - %s\n", cond ? "ok" : "not ok", n_tests, text);
}

/* The tray's connection and the one the tests read it from. Both are in this
 * process, so every call is asynchronous and the main context runs until the
 * reply comes. */
static GDBusConnection *bus, *client;
static const char *tray_name;

struct reply {
	int done;
	GVariant *value;
	GError *error;
};

static void on_reply(GObject *source, GAsyncResult *res, gpointer data)
{
	struct reply *r = data;

	r->value = g_dbus_connection_call_finish(G_DBUS_CONNECTION(source), res,
		&r->error);
	r->done = 1;
}

static void drain(void)
{
	while (g_main_context_iteration(NULL, FALSE))
		;
}

/* 1 when FILE contains TEXT, after running the main context for up to 5
 * seconds until it does. */
static int wait_for_text(const char *file, const char *text)
{
	char *buf;
	int i, found = 0;

	for (i = 0; i < 500 && !found; i++) {
		drain();
		buf = NULL;
		g_file_get_contents(file, &buf, NULL, NULL);
		found = buf != NULL && strstr(buf, text) != NULL;
		g_free(buf);
		if (!found)
			g_usleep(10000);
	}
	return found;
}

/* A watcher on the client connection: it records the argument and the
 * sender of RegisterStatusNotifierItem. */
static char *registered_service, *registered_sender;

static void on_watcher_method(GDBusConnection *c, const char *sender,
	const char *path, const char *iface, const char *method,
	GVariant *params, GDBusMethodInvocation *inv, gpointer data)
{
	(void)c; (void)path; (void)iface; (void)method; (void)data;
	g_free(registered_service);
	g_variant_get(params, "(s)", &registered_service);
	g_free(registered_sender);
	registered_sender = g_strdup(sender);
	g_dbus_method_invocation_return_value(inv, NULL);
}

static const GDBusInterfaceVTable watcher_vtable = {
	on_watcher_method, NULL, NULL, { 0 }
};

static void start_watcher(void)
{
	GVariant *reply;
	GDBusNodeInfo *node = g_dbus_node_info_new_for_xml(
		"<node><interface name='org.kde.StatusNotifierWatcher'>"
		"<method name='RegisterStatusNotifierItem'>"
		"<arg name='service' type='s' direction='in'/>"
		"</method></interface></node>", NULL);

	g_dbus_connection_register_object(client, "/StatusNotifierWatcher",
		node->interfaces[0], &watcher_vtable, NULL, NULL, NULL);
	g_dbus_node_info_unref(node);
	g_bus_own_name_on_connection(client, "org.kde.StatusNotifierWatcher",
		G_BUS_NAME_OWNER_FLAGS_NONE, NULL, NULL, NULL, NULL);
	/* A call to the bus after the name request: its reply comes after
	 * the name is ours. */
	reply = g_dbus_connection_call_sync(client, "org.freedesktop.DBus",
		"/org/freedesktop/DBus", "org.freedesktop.DBus", "GetId", NULL,
		NULL, G_DBUS_CALL_FLAGS_NONE, -1, NULL, NULL);
	if (reply != NULL)
		g_variant_unref(reply);
	drain();
}

/* Call a method of the tray; the reply, or NULL with *ERROR set. */
static GVariant *call(const char *path, const char *iface, const char *method,
	GVariant *params, GError **error)
{
	struct reply r = { 0, NULL, NULL };

	g_dbus_connection_call(client, tray_name, path, iface, method, params,
		NULL, G_DBUS_CALL_FLAGS_NONE, 5000, NULL, on_reply, &r);
	while (!r.done)
		g_main_context_iteration(NULL, TRUE);
	drain();
	if (error != NULL)
		*error = r.error;
	else if (r.error != NULL)
		g_error_free(r.error);
	return r.value;
}

/* A property of the item as a string ("" when it cannot be read). */
static char *item_get(const char *prop)
{
	GVariant *reply, *value;
	char *text;

	reply = call(ITEM_PATH, "org.freedesktop.DBus.Properties",
		"Get", g_variant_new("(ss)", "org.kde.StatusNotifierItem", prop),
		NULL);
	if (reply == NULL)
		return g_strdup("");
	g_variant_get(reply, "(v)", &value);
	text = g_variant_print(value, FALSE);
	g_variant_unref(value);
	g_variant_unref(reply);
	return text;
}

static int n_new_icon, n_new_tool_tip;

static void on_item_signal(GDBusConnection *c, const char *sender,
	const char *path, const char *iface, const char *signal,
	GVariant *params, gpointer data)
{
	(void)c; (void)sender; (void)path; (void)iface; (void)params; (void)data;
	if (strcmp(signal, "NewIcon") == 0)
		n_new_icon++;
	else if (strcmp(signal, "NewToolTip") == 0)
		n_new_tool_tip++;
}

/* su_sni_set, then the number of NewIcon and NewToolTip signals it gave. */
static void set_and_count(struct su_sni *s, const char *icon, const char *line,
	int want_icon, int want_tool_tip, const char *text)
{
	char *ignored;

	n_new_icon = n_new_tool_tip = 0;
	su_sni_set(s, icon, line);
	/* A call after the signals: its reply comes after them. */
	ignored = item_get("Id");
	g_free(ignored);
	ok(n_new_icon == want_icon && n_new_tool_tip == want_tool_tip, text);
}

/* The entry of the menu layout with this label: its id, or -1; *ENABLED is
 * 0 when the entry has enabled false. */
static int find_entry(const char *label, int *enabled)
{
	GVariant *reply, *layout, *children, *child, *props;
	GVariantIter iter;
	const char *l;
	gint32 id;
	gboolean en;
	int found = -1;

	reply = call("/MenuBar", "com.canonical.dbusmenu", "GetLayout",
		g_variant_new("(iias)", 0, -1, NULL), NULL);
	if (reply == NULL)
		return -1;
	layout = g_variant_get_child_value(reply, 1);
	children = g_variant_get_child_value(layout, 2);
	g_variant_iter_init(&iter, children);
	while (found < 0 && g_variant_iter_next(&iter, "v", &child)) {
		g_variant_get(child, "(i@a{sv}av)", &id, &props, NULL);
		if (g_variant_lookup(props, "label", "&s", &l)
				&& strcmp(l, label) == 0) {
			found = id;
			*enabled = !(g_variant_lookup(props, "enabled", "b", &en) && !en);
		}
		g_variant_unref(props);
		g_variant_unref(child);
	}
	g_variant_unref(children);
	g_variant_unref(layout);
	g_variant_unref(reply);
	return found;
}

/* The answers su_sni_register gave to its callback: how many, and the last
 * one (1 registered, 0 not). */
static int n_answers, last_answer = -1;

static void on_registered(int ok, void *data)
{
	(void)data;
	n_answers++;
	last_answer = ok;
}

/* Run the main context until the callback has been called COUNT times, for
 * up to 5 seconds. */
static void wait_for_answers(int count)
{
	int i;

	for (i = 0; i < 500 && n_answers < count; i++) {
		drain();
		if (n_answers < count)
			g_usleep(10000);
	}
}

static int n_chosen;
static enum su_menu_item last_chosen;

static void on_menu(enum su_menu_item item, void *data)
{
	(void)data;
	n_chosen++;
	last_chosen = item;
}

static void click(int id)
{
	GVariant *reply;

	reply = call("/MenuBar", "com.canonical.dbusmenu", "Event",
		g_variant_new("(isvu)", id, "clicked", g_variant_new_int32(0), 0),
		NULL);
	if (reply != NULL)
		g_variant_unref(reply);
}

int main(int argc, char **argv)
{
	char dir[] = "/tmp/test_sni.XXXXXX";
	char log[64], errfile[64], cmd[128];
	char *address;
	int saved_err, fd;
	struct su_sni *s;
	struct su_menu *m;
	GError *error = NULL;
	GVariant *reply;
	char *text;
	int id, enabled;

	(void)argc;
	/* Start again under dbus-run-session, which gives a session bus of our
	 * own and ends it when this program ends. */
	if (getenv("TEST_SNI_OWN_BUS") == NULL) {
		setenv("TEST_SNI_OWN_BUS", "1", 1);
		execlp("dbus-run-session", "dbus-run-session", "--", argv[0],
			(char *)NULL);
		perror("test_sni: cannot run dbus-run-session");
		return 1;
	}
	if (g_mkdtemp(dir) == NULL)
		return 1;
	snprintf(log, sizeof(log), "%s/tray.log", dir);
	snprintf(errfile, sizeof(errfile), "%s/err", dir);
	su_log_set_path(log);
	bus = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, NULL);
	address = g_dbus_address_get_for_bus_sync(G_BUS_TYPE_SESSION, NULL, NULL);
	client = g_dbus_connection_new_for_address_sync(address,
		G_DBUS_CONNECTION_FLAGS_AUTHENTICATION_CLIENT
		| G_DBUS_CONNECTION_FLAGS_MESSAGE_BUS_CONNECTION,
		NULL, NULL, NULL);
	g_free(address);
	if (bus == NULL || client == NULL) {
		fprintf(stderr, "test_sni: no session bus\n");
		return 1;
	}
	tray_name = g_dbus_connection_get_unique_name(bus);
	g_dbus_connection_signal_subscribe(client, tray_name,
		"org.kde.StatusNotifierItem", NULL, ITEM_PATH, NULL,
		G_DBUS_SIGNAL_FLAGS_NONE, on_item_signal, NULL, NULL);

	/* The item */
	s = su_sni_new(bus, "/MenuBar");
	ok(s != NULL, "the item is exported");
	set_and_count(s, "slack-update-unknown", "No check result yet", 1, 1,
		"a first state gives NewIcon and NewToolTip");
	set_and_count(s, "slack-update-unknown", "No check result yet", 0, 0,
		"the same state gives no signal");
	set_and_count(s, "slack-update-unknown", "Checked 5 minutes ago", 0, 1,
		"a new line gives NewToolTip only");
	set_and_count(s, "slack-update-available", "Checked 5 minutes ago", 1, 1,
		"a new icon gives NewIcon and NewToolTip");
	text = item_get("IconName");
	ok(strcmp(text, "'slack-update-available'") == 0, "IconName follows");
	g_free(text);
	text = item_get("ToolTip");
	ok(strcmp(text, "('slack-update-available', [], "
		"'Checked 5 minutes ago', '')") == 0, "ToolTip follows");
	g_free(text);
	reply = call(ITEM_PATH, "org.freedesktop.DBus.Properties",
		"Get", g_variant_new("(ss)", "org.kde.StatusNotifierItem", "Bogus"),
		&error);
	ok(reply == NULL && error != NULL, "an unknown property is an error");
	g_clear_error(&error);
	reply = call(ITEM_PATH, "org.kde.StatusNotifierItem",
		"Activate", g_variant_new("(ii)", 0, 0), &error);
	ok(reply != NULL && error == NULL, "Activate answers and does nothing");
	if (reply != NULL)
		g_variant_unref(reply);
	g_clear_error(&error);
	reply = call(ITEM_PATH, "org.kde.StatusNotifierItem",
		"Scroll", g_variant_new("(is)", 1, "vertical"), &error);
	ok(reply != NULL && error == NULL, "Scroll answers and does nothing");
	if (reply != NULL)
		g_variant_unref(reply);
	g_clear_error(&error);

	/* su_log writes to standard error too: keep it in a file. */
	fflush(stderr);
	saved_err = dup(2);
	fd = open(errfile, O_WRONLY | O_CREAT | O_TRUNC, 0600);
	dup2(fd, 2);
	close(fd);
	su_sni_register(s, on_registered, NULL);
	ok(wait_for_text(log, "cannot register with the tray host"),
		"a registration without a watcher is logged as failed");
	wait_for_answers(1);
	ok(n_answers == 1 && last_answer == 0,
		"a failed registration answers 0 to the callback");
	start_watcher();
	su_sni_register(s, on_registered, NULL);
	ok(wait_for_text(log, "registered with the tray host"),
		"a registration the watcher accepts is logged");
	wait_for_answers(2);
	ok(n_answers == 2 && last_answer == 1,
		"an accepted registration answers 1 to the callback");
	fflush(stderr);
	dup2(saved_err, 2);
	close(saved_err);
	ok(registered_service != NULL
		&& strcmp(registered_service, ITEM_PATH) == 0,
		"the registration argument is the object path of the item");
	ok(registered_sender != NULL
		&& strcmp(registered_sender, tray_name) == 0,
		"the registration comes from the connection of the item");

	/* The menu */
	m = su_menu_new("/MenuBar", on_menu, NULL);
	su_menu_set_line(m, "No check result yet");
	drain();
	id = find_entry("No check result yet", &enabled);
	ok(id >= 0 && !enabled, "the status line is a disabled entry");
	su_menu_set_line(m, "Updates available");
	ok(find_entry("Updates available", &enabled) == id,
		"su_menu_set_line changes the first entry");
	ok(find_entry("Check now", &enabled) >= 0 && enabled,
		"Check now is enabled");
	su_menu_set_enabled(m, SU_MENU_CHECK, 0);
	ok(find_entry("Check now", &enabled) >= 0 && !enabled,
		"su_menu_set_enabled 0 disables Check now");
	su_menu_set_enabled(m, SU_MENU_CHECK, 1);
	ok(find_entry("Check now", &enabled) >= 0 && enabled,
		"su_menu_set_enabled 1 enables it again");
	su_menu_set_update_label(m, 1);
	ok(find_entry("Show the running update", &enabled) >= 0
		&& find_entry("Update", &enabled) < 0,
		"a run going on: Show the running update");
	su_menu_set_update_label(m, 0);
	ok(find_entry("Update", &enabled) >= 0
		&& find_entry("Show the running update", &enabled) < 0,
		"no run: Update");

	click(find_entry("Show status", &enabled));
	ok(n_chosen == 1 && last_chosen == SU_MENU_STATUS,
		"a click on Show status calls back with SU_MENU_STATUS");
	click(find_entry("Check now", &enabled));
	ok(n_chosen == 2 && last_chosen == SU_MENU_CHECK,
		"a click on Check now calls back with SU_MENU_CHECK");
	click(find_entry("Update", &enabled));
	ok(n_chosen == 3 && last_chosen == SU_MENU_UPDATE,
		"a click on Update calls back with SU_MENU_UPDATE");
	click(id);
	ok(n_chosen == 3, "a click on the status line calls nothing back");

	printf("1..%d\n", n_tests);
	g_object_unref(client);
	snprintf(cmd, sizeof(cmd), "rm -rf '%s'", dir);
	if (system(cmd) != 0)
		return 1;
	return n_failed ? 1 : 0;
}
