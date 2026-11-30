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

#include "sni.h"

#include "log.h"

#include <string.h>

/* The object path of appindicator items. xapp-sn-watcher (Cinnamon) ignores
 * ItemIsMenu and opens the menu on a left click only for items under
 * /org/ayatana/NotificationItem/; for others it calls Activate. The item is
 * registered by this path: watchers take the bus name from the sender. */
#define ITEM_PATH "/org/ayatana/NotificationItem/slack_update"
#define ITEM_IFACE "org.kde.StatusNotifierItem"
#define WATCHER_NAME "org.kde.StatusNotifierWatcher"
#define WATCHER_PATH "/StatusNotifierWatcher"

/* Hosts read the item with GetAll and follow the New* signals below, not
 * PropertiesChanged. */
static const char introspection[] =
	"<node>"
	" <interface name='" ITEM_IFACE "'>"
	"  <property name='Category' type='s' access='read'/>"
	"  <property name='Id' type='s' access='read'/>"
	"  <property name='Title' type='s' access='read'/>"
	"  <property name='Status' type='s' access='read'/>"
	"  <property name='WindowId' type='i' access='read'/>"
	"  <property name='IconThemePath' type='s' access='read'/>"
	"  <property name='IconName' type='s' access='read'/>"
	"  <property name='IconPixmap' type='a(iiay)' access='read'/>"
	"  <property name='OverlayIconName' type='s' access='read'/>"
	"  <property name='OverlayIconPixmap' type='a(iiay)' access='read'/>"
	"  <property name='AttentionIconName' type='s' access='read'/>"
	"  <property name='AttentionIconPixmap' type='a(iiay)' access='read'/>"
	"  <property name='AttentionMovieName' type='s' access='read'/>"
	"  <property name='ToolTip' type='(sa(iiay)ss)' access='read'/>"
	"  <property name='ItemIsMenu' type='b' access='read'/>"
	"  <property name='Menu' type='o' access='read'/>"
	"  <method name='ContextMenu'>"
	"   <arg name='x' type='i' direction='in'/>"
	"   <arg name='y' type='i' direction='in'/>"
	"  </method>"
	"  <method name='Activate'>"
	"   <arg name='x' type='i' direction='in'/>"
	"   <arg name='y' type='i' direction='in'/>"
	"  </method>"
	"  <method name='SecondaryActivate'>"
	"   <arg name='x' type='i' direction='in'/>"
	"   <arg name='y' type='i' direction='in'/>"
	"  </method>"
	"  <method name='Scroll'>"
	"   <arg name='delta' type='i' direction='in'/>"
	"   <arg name='orientation' type='s' direction='in'/>"
	"  </method>"
	"  <signal name='NewTitle'/>"
	"  <signal name='NewIcon'/>"
	"  <signal name='NewAttentionIcon'/>"
	"  <signal name='NewOverlayIcon'/>"
	"  <signal name='NewToolTip'/>"
	"  <signal name='NewStatus'>"
	"   <arg name='status' type='s'/>"
	"  </signal>"
	" </interface>"
	"</node>";

struct su_sni {
	GDBusConnection *bus;
	char *menu_path;
	char *icon_name;
	char *line;
};

/* The methods do nothing: the item is a menu (ItemIsMenu), and the host
 * opens it. */
static void on_method(GDBusConnection *c, const char *sender, const char *path,
	const char *iface, const char *method, GVariant *params,
	GDBusMethodInvocation *inv, gpointer data)
{
	(void)c; (void)sender; (void)path; (void)iface; (void)method;
	(void)params; (void)data;
	g_dbus_method_invocation_return_value(inv, NULL);
}

static GVariant *empty_pixmaps(void)
{
	return g_variant_new_array(G_VARIANT_TYPE("(iiay)"), NULL, 0);
}

static GVariant *on_get(GDBusConnection *c, const char *sender,
	const char *path, const char *iface, const char *prop,
	GError **error, gpointer data)
{
	struct su_sni *s = data;

	(void)c; (void)sender; (void)path; (void)iface;
	if (strcmp(prop, "Category") == 0)
		return g_variant_new_string("SystemServices");
	if (strcmp(prop, "Id") == 0 || strcmp(prop, "Title") == 0)
		return g_variant_new_string("slack-update");
	if (strcmp(prop, "Status") == 0)
		return g_variant_new_string("Active");
	if (strcmp(prop, "WindowId") == 0)
		return g_variant_new_int32(0);
	if (strcmp(prop, "IconName") == 0)
		return g_variant_new_string(s->icon_name);
	if (strcmp(prop, "IconPixmap") == 0
			|| strcmp(prop, "OverlayIconPixmap") == 0
			|| strcmp(prop, "AttentionIconPixmap") == 0)
		return empty_pixmaps();
	if (strcmp(prop, "IconThemePath") == 0
			|| strcmp(prop, "OverlayIconName") == 0
			|| strcmp(prop, "AttentionIconName") == 0
			|| strcmp(prop, "AttentionMovieName") == 0)
		return g_variant_new_string("");
	if (strcmp(prop, "ToolTip") == 0)
		return g_variant_new("(s@a(iiay)ss)", s->icon_name,
			empty_pixmaps(), s->line, "");
	if (strcmp(prop, "ItemIsMenu") == 0)
		return g_variant_new_boolean(TRUE);
	if (strcmp(prop, "Menu") == 0)
		return g_variant_new_object_path(s->menu_path);
	g_set_error(error, G_DBUS_ERROR, G_DBUS_ERROR_UNKNOWN_PROPERTY,
		"no property %s", prop);
	return NULL;
}

static const GDBusInterfaceVTable vtable = { on_method, on_get, NULL, { 0 } };

struct su_sni *su_sni_new(GDBusConnection *bus, const char *menu_path)
{
	GDBusNodeInfo *node;
	GError *error = NULL;
	struct su_sni *s;
	guint id;

	node = g_dbus_node_info_new_for_xml(introspection, NULL);
	s = g_new0(struct su_sni, 1);
	s->bus = g_object_ref(bus);
	s->menu_path = g_strdup(menu_path);
	s->icon_name = g_strdup("");
	s->line = g_strdup("");
	id = g_dbus_connection_register_object(bus, ITEM_PATH,
		node->interfaces[0], &vtable, s, NULL, &error);
	g_dbus_node_info_unref(node);
	if (id == 0) {
		su_log("cannot export the tray item: %s", error->message);
		g_error_free(error);
		g_object_unref(s->bus);
		g_free(s->menu_path);
		g_free(s->icon_name);
		g_free(s->line);
		g_free(s);
		return NULL;
	}
	return s;
}

static void emit(struct su_sni *s, const char *signal)
{
	g_dbus_connection_emit_signal(s->bus, NULL, ITEM_PATH, ITEM_IFACE,
		signal, NULL, NULL);
}

void su_sni_set(struct su_sni *s, const char *icon_name, const char *line)
{
	int new_icon = strcmp(s->icon_name, icon_name) != 0;
	int new_line = strcmp(s->line, line) != 0;

	if (new_icon) {
		g_free(s->icon_name);
		s->icon_name = g_strdup(icon_name);
		emit(s, "NewIcon");
	}
	if (new_line) {
		g_free(s->line);
		s->line = g_strdup(line);
	}
	if (new_icon || new_line)
		emit(s, "NewToolTip");
}

struct registration {
	su_sni_registered_fn done;
	void *data;
};

static void on_registered(GObject *source, GAsyncResult *res, gpointer data)
{
	struct registration *r = data;
	GError *error = NULL;
	GVariant *reply;
	int ok;

	reply = g_dbus_connection_call_finish(G_DBUS_CONNECTION(source), res,
		&error);
	ok = reply != NULL;
	if (!ok) {
		su_log("cannot register with the tray host: %s", error->message);
		g_error_free(error);
	} else {
		su_log("registered with the tray host");
		g_variant_unref(reply);
	}
	r->done(ok, r->data);
	g_free(r);
}

/* Not a synchronous call: it would hold back the calls of a host that reads
 * the item before it answers, until the call times out. */
void su_sni_register(struct su_sni *s, su_sni_registered_fn done, void *data)
{
	struct registration *r = g_new(struct registration, 1);

	r->done = done;
	r->data = data;
	g_dbus_connection_call(s->bus, WATCHER_NAME, WATCHER_PATH,
		WATCHER_NAME, "RegisterStatusNotifierItem",
		g_variant_new("(s)", ITEM_PATH),
		NULL, G_DBUS_CALL_FLAGS_NONE, -1, NULL, on_registered, r);
}
