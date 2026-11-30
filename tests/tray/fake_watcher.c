/*
 * fake_watcher - a fake StatusNotifier watcher and host for the tray tests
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

/*
 * Owns org.kde.StatusNotifierWatcher on the session bus and exports the
 * watcher at /StatusNotifierWatcher.
 *
 *   --host               a host is registered from the start
 *   --host-after SECONDS a host is registered after SECONDS (may be a fraction)
 *   --log FILE           append one line per item registration: the bus
 *                        name and the object path of the item, with a space
 *   --read-first         read the item with GetAll, print it on standard
 *                        output, and only then answer (and log) the
 *                        registration
 *   --refuse-first       answer the first item registration with an error,
 *                        and do not log it
 *   --host-again SECONDS emit StatusNotifierHostRegistered after SECONDS,
 *                        whether a host is registered or not, as when a
 *                        second host comes
 *
 * It exits 0 on SIGTERM or SIGINT, 1 when it cannot own the name.
 */

#include <gio/gio.h>
#include <glib-unix.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define WATCHER_NAME "org.kde.StatusNotifierWatcher"
#define WATCHER_PATH "/StatusNotifierWatcher"

static const char introspection[] =
	"<node>"
	" <interface name='org.kde.StatusNotifierWatcher'>"
	"  <method name='RegisterStatusNotifierItem'>"
	"   <arg name='service' type='s' direction='in'/>"
	"  </method>"
	"  <method name='RegisterStatusNotifierHost'>"
	"   <arg name='service' type='s' direction='in'/>"
	"  </method>"
	"  <property name='RegisteredStatusNotifierItems' type='as' access='read'/>"
	"  <property name='IsStatusNotifierHostRegistered' type='b' access='read'/>"
	"  <property name='ProtocolVersion' type='i' access='read'/>"
	"  <signal name='StatusNotifierItemRegistered'>"
	"   <arg type='s'/>"
	"  </signal>"
	"  <signal name='StatusNotifierItemUnregistered'>"
	"   <arg type='s'/>"
	"  </signal>"
	"  <signal name='StatusNotifierHostRegistered'/>"
	"  <signal name='StatusNotifierHostUnregistered'/>"
	" </interface>"
	"</node>";

static GMainLoop *loop;
static GDBusConnection *conn;
static GPtrArray *items;
static gboolean host;
static const char *log_file;
static gboolean read_first;
static gboolean refuse_first;
static int status;

static void emit(const char *signal, GVariant *params)
{
	if (conn != NULL)
		g_dbus_connection_emit_signal(conn, NULL, WATCHER_PATH,
			WATCHER_NAME, signal, params, NULL);
}

static void set_host(void)
{
	if (host)
		return;
	host = TRUE;
	emit("StatusNotifierHostRegistered", NULL);
}

/* The item of a RegisterStatusNotifierItem call, as xapp-sn-watcher and
 * KDE's watcher read it: an argument that starts with "/" is an object path
 * of the sender; anything else is a bus name, with the item at
 * /StatusNotifierItem. */
static void resolve(GDBusMethodInvocation *inv, const char **bus_name,
	const char **path)
{
	const char *service;

	g_variant_get(g_dbus_method_invocation_get_parameters(inv), "(&s)",
		&service);
	if (service[0] == '/') {
		*bus_name = g_dbus_method_invocation_get_sender(inv);
		*path = service;
	} else {
		*bus_name = service;
		*path = "/StatusNotifierItem";
	}
}

static void log_item(const char *bus_name, const char *path)
{
	FILE *f;

	if (log_file == NULL)
		return;
	f = fopen(log_file, "a");
	if (f == NULL) {
		fprintf(stderr, "fake_watcher: cannot write %s\n", log_file);
		return;
	}
	fprintf(f, "%s %s\n", bus_name, path);
	fclose(f);
}

/* Log the item, add it as "bus name/path" (the form of KDE's watcher), emit
 * the signal, and answer the call. */
static void register_item(GDBusMethodInvocation *inv)
{
	const char *bus_name, *path;
	char *item;

	resolve(inv, &bus_name, &path);
	log_item(bus_name, path);
	item = g_strdup_printf("%s%s", bus_name, path);
	g_ptr_array_add(items, item);
	emit("StatusNotifierItemRegistered", g_variant_new("(s)", item));
	g_dbus_method_invocation_return_value(inv, NULL);
}

/* After the GetAll of --read-first: print the item, then register it. */
static void on_read(GObject *source, GAsyncResult *res, gpointer data)
{
	GError *error = NULL;
	GVariant *reply;
	char *text;

	reply = g_dbus_connection_call_finish(G_DBUS_CONNECTION(source), res,
		&error);
	if (reply == NULL) {
		fprintf(stderr, "fake_watcher: cannot read the item: %s\n",
			error->message);
		g_error_free(error);
	} else {
		text = g_variant_print(reply, FALSE);
		printf("%s\n", text);
		fflush(stdout);
		g_free(text);
		g_variant_unref(reply);
	}
	register_item(data);
}

static void on_method(GDBusConnection *c, const char *sender, const char *path,
	const char *iface, const char *method, GVariant *params,
	GDBusMethodInvocation *inv, gpointer data)
{
	const char *item_bus_name, *item_path;

	(void)sender; (void)path; (void)iface; (void)params; (void)data;
	if (strcmp(method, "RegisterStatusNotifierItem") != 0) {
		set_host();
		g_dbus_method_invocation_return_value(inv, NULL);
	} else if (refuse_first) {
		refuse_first = FALSE;
		g_dbus_method_invocation_return_dbus_error(inv,
			"org.freedesktop.DBus.Error.Failed",
			"refused by --refuse-first");
	} else if (read_first) {
		resolve(inv, &item_bus_name, &item_path);
		g_dbus_connection_call(c, item_bus_name, item_path,
			"org.freedesktop.DBus.Properties", "GetAll",
			g_variant_new("(s)", "org.kde.StatusNotifierItem"),
			G_VARIANT_TYPE("(a{sv})"), G_DBUS_CALL_FLAGS_NONE, -1,
			NULL, on_read, inv);
	} else {
		register_item(inv);
	}
}

static GVariant *on_get(GDBusConnection *c, const char *sender,
	const char *path, const char *iface, const char *prop,
	GError **error, gpointer data)
{
	(void)c; (void)sender; (void)path; (void)iface; (void)error; (void)data;
	if (strcmp(prop, "RegisteredStatusNotifierItems") == 0)
		return g_variant_new_strv((const char *const *)items->pdata,
			(gssize)items->len);
	if (strcmp(prop, "IsStatusNotifierHostRegistered") == 0)
		return g_variant_new_boolean(host);
	return g_variant_new_int32(0);
}

static const GDBusInterfaceVTable vtable = { on_method, on_get, NULL, { 0 } };

static void on_bus(GDBusConnection *c, const char *name, gpointer data)
{
	GDBusNodeInfo *node = data;
	GError *error = NULL;

	(void)name;
	conn = c;
	if (g_dbus_connection_register_object(c, WATCHER_PATH,
			node->interfaces[0], &vtable, NULL, NULL, &error) == 0) {
		fprintf(stderr, "fake_watcher: %s\n", error->message);
		g_error_free(error);
		status = 1;
		g_main_loop_quit(loop);
	}
}

static void on_lost(GDBusConnection *c, const char *name, gpointer data)
{
	(void)c; (void)data;
	fprintf(stderr, "fake_watcher: cannot own %s\n", name);
	status = 1;
	g_main_loop_quit(loop);
}

static gboolean on_host_timer(gpointer data)
{
	(void)data;
	set_host();
	return G_SOURCE_REMOVE;
}

static gboolean on_host_again(gpointer data)
{
	(void)data;
	host = TRUE;
	emit("StatusNotifierHostRegistered", NULL);
	return G_SOURCE_REMOVE;
}

static gboolean on_signal(gpointer data)
{
	(void)data;
	g_main_loop_quit(loop);
	return G_SOURCE_REMOVE;
}

static void usage(void)
{
	fprintf(stderr, "usage: fake_watcher [--host] [--host-after SECONDS] "
		"[--log FILE] [--read-first] [--refuse-first] "
		"[--host-again SECONDS]\n");
	exit(64);
}

int main(int argc, char **argv)
{
	GDBusNodeInfo *node;
	double host_after = -1, host_again = -1;
	guint owner;
	int i;

	for (i = 1; i < argc; i++) {
		if (strcmp(argv[i], "--host") == 0)
			host = TRUE;
		else if (strcmp(argv[i], "--host-after") == 0 && i + 1 < argc)
			host_after = g_ascii_strtod(argv[++i], NULL);
		else if (strcmp(argv[i], "--log") == 0 && i + 1 < argc)
			log_file = argv[++i];
		else if (strcmp(argv[i], "--read-first") == 0)
			read_first = TRUE;
		else if (strcmp(argv[i], "--refuse-first") == 0)
			refuse_first = TRUE;
		else if (strcmp(argv[i], "--host-again") == 0 && i + 1 < argc)
			host_again = g_ascii_strtod(argv[++i], NULL);
		else
			usage();
	}

	items = g_ptr_array_new_with_free_func(g_free);
	node = g_dbus_node_info_new_for_xml(introspection, NULL);
	loop = g_main_loop_new(NULL, FALSE);
	g_unix_signal_add(SIGTERM, on_signal, NULL);
	g_unix_signal_add(SIGINT, on_signal, NULL);
	if (host_after >= 0)
		g_timeout_add((guint)(host_after * 1000), on_host_timer, NULL);
	if (host_again >= 0)
		g_timeout_add((guint)(host_again * 1000), on_host_again, NULL);
	owner = g_bus_own_name(G_BUS_TYPE_SESSION, WATCHER_NAME,
		G_BUS_NAME_OWNER_FLAGS_DO_NOT_QUEUE, on_bus, NULL, on_lost,
		node, NULL);
	g_main_loop_run(loop);
	g_bus_unown_name(owner);
	g_main_loop_unref(loop);
	g_dbus_node_info_unref(node);
	g_ptr_array_free(items, TRUE);
	return status;
}
