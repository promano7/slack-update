/*
 * slack-update-tray - tray icon of slack-update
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

#include "log.h"
#include "menu.h"
#include "sni.h"
#include "state.h"
#include "terminal.h"

#include <gio/gio.h>
#include <glib-unix.h>
#include <sys/wait.h>
#include <stdio.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#ifndef SU_VERSION
#define SU_VERSION "unknown"
#endif

#define TRAY_NAME "io.github.promano7.SlackUpdate.Tray"
#define WATCHER_NAME "org.kde.StatusNotifierWatcher"
#define WATCHER_PATH "/StatusNotifierWatcher"
#define MENU_PATH "/MenuBar"
#define RUN_DIR "/var/lib/slack-update"
#define HOST_WAIT 120     /* seconds to wait for a first tray host */
#define READ_EVERY 60     /* seconds between two reads of the state files */
/* The timers count milliseconds, because g_timeout_add_seconds may fire its
 * first time almost a second late; so a number of seconds must fit a guint
 * once multiplied by 1000. */
#define MAX_SECONDS (G_MAXUINT / 1000)

struct tray {
	GMainLoop *loop;
	GDBusConnection *bus;
	struct su_sni *sni;
	struct su_menu *menu;
	char *status_path;     /* NULL when there is no state directory */
	char *state_dir;
	char *run_dir;
	GFileMonitor *state_monitor, *run_monitor;
	GFileMonitor *user_exit_monitor, *user_lock_monitor;
	guint read_every;
	enum su_run run;       /* of the last read, for the menu */
	int checking;          /* "slack-update check" is running */

	int started;           /* the well-known name is ours */
	const char *end;       /* why the loop ends; NULL while it runs */
	int exit_code;

	/* The tray host. A watcher that appears or vanishes starts a new
	 * generation; answers that come from an older one are dropped. */
	unsigned gen;
	int registering;       /* a registration is waiting for its answer */
	int registered;        /* the watcher now on the bus has the item */
	int ever_registered;   /* from then on the host is waited for forever */
	guint wait_id;         /* the first wait for a host */
	int wait_over;
};

/* The tray and the generation of the watcher a call was made for. */
struct gen_ref {
	struct tray *t;
	unsigned gen;
};

static struct gen_ref *gen_ref(struct tray *t)
{
	struct gen_ref *r = g_new(struct gen_ref, 1);

	r->t = t;
	r->gen = t->gen;
	return r;
}

/* End the main loop with CODE; the first reason given is the one logged. */
static void quit(struct tray *t, int code, const char *why)
{
	if (t->end != NULL)
		return;
	t->end = why;
	t->exit_code = code;
	g_main_loop_quit(t->loop);
}

/* --- the state files --- */

static void read_state(struct tray *t)
{
	struct su_status st = { SU_CHECK_UNKNOWN, 0, 0 };
	enum su_display d;
	char line[128];

	if (t->status_path != NULL)
		su_status_read(t->status_path, &st);
	t->run = su_run_read(t->run_dir, su_lock_probe);
	if (t->run != SU_RUN_GOING && t->state_dir != NULL &&
		su_user_run_going(t->state_dir, su_lock_probe))
		t->run = SU_RUN_GOING;
	d = su_display_pick(&st, t->run);
	su_status_line(d, &st, time(NULL), line, sizeof(line));
	su_sni_set(t->sni, su_display_icon(d), line);
	su_menu_set_line(t->menu, line);
	su_menu_set_update_label(t->menu, t->run == SU_RUN_GOING);
}

static int is_named(GFile *file, const char *name)
{
	char *base;
	int same;

	if (file == NULL)
		return 0;
	base = g_file_get_basename(file);
	same = base != NULL && strcmp(base, name) == 0;
	g_free(base);
	return same;
}

/* status and run-state are replaced by rename: a rename to the name counts
 * as much as a change of the file. */
static void on_dir_changed(GFileMonitor *monitor, GFile *file, GFile *other,
	GFileMonitorEvent event, gpointer data)
{
	const char *name = g_object_get_data(G_OBJECT(monitor), "su-name");

	(void)event;
	if (is_named(file, name) || is_named(other, name))
		read_state(data);
}

/* Watch DIR for changes to NAME; GIO also watches a directory that does not
 * exist yet. NULL, with a log line, when it cannot: the timed read is left. */
static GFileMonitor *watch_dir(struct tray *t, const char *dir,
	const char *name)
{
	GFile *file = g_file_new_for_path(dir);
	GError *error = NULL;
	GFileMonitor *m;

	m = g_file_monitor_directory(file, G_FILE_MONITOR_WATCH_MOVES, NULL,
		&error);
	g_object_unref(file);
	if (m == NULL) {
		su_log("cannot watch %s: %s; reading it every %u seconds", dir,
			error->message, t->read_every);
		g_error_free(error);
		return NULL;
	}
	g_object_set_data(G_OBJECT(m), "su-name", (gpointer)name);
	g_signal_connect(m, "changed", G_CALLBACK(on_dir_changed), t);
	return m;
}

static gboolean on_read_timer(gpointer data)
{
	read_state(data);
	return G_SOURCE_CONTINUE;
}

/* --- the tray host --- */

static void no_host(struct tray *t)
{
	su_log("no tray host on the session bus; updates are still notified by watch");
	quit(t, 0, "no tray host");
}

static void on_registered(int ok, void *data)
{
	struct gen_ref *r = data;
	struct tray *t = r->t;

	if (r->gen == t->gen) {
		t->registering = 0;
		t->registered = ok;
		if (ok && !t->ever_registered) {
			t->ever_registered = 1;
			if (t->wait_id != 0)
				g_source_remove(t->wait_id);
			t->wait_id = 0;
		}
		/* A failed registration is tried again on the next
		 * StatusNotifierHostRegistered or watcher on the bus. */
		if (!ok && t->wait_over && !t->ever_registered)
			no_host(t);
	}
	g_free(r);
}

/* A host is on the bus: register, unless the item already is, or is being,
 * registered with this watcher. */
static void host_found(struct tray *t)
{
	if (t->registered || t->registering)
		return;
	t->registering = 1;
	su_sni_register(t->sni, on_registered, gen_ref(t));
}

static void on_host_property(GObject *source, GAsyncResult *res, gpointer data)
{
	struct gen_ref *r = data;
	struct tray *t = r->t;
	unsigned gen = r->gen;
	GError *error = NULL;
	GVariant *reply, *value;

	g_free(r);
	reply = g_dbus_connection_call_finish(G_DBUS_CONNECTION(source), res,
		&error);
	if (gen != t->gen) {
		g_clear_error(&error);
		if (reply != NULL)
			g_variant_unref(reply);
		return;
	}
	if (reply == NULL) {
		su_log("cannot read IsStatusNotifierHostRegistered: %s",
			error->message);
		g_error_free(error);
		return;
	}
	g_variant_get(reply, "(v)", &value);
	if (g_variant_is_of_type(value, G_VARIANT_TYPE_BOOLEAN)
			&& g_variant_get_boolean(value))
		host_found(t);
	else
		su_log("the watcher has no tray host yet; waiting for one");
	g_variant_unref(value);
	g_variant_unref(reply);
}

static void on_watcher_appeared(GDBusConnection *bus, const char *name,
	const char *owner, gpointer data)
{
	struct tray *t = data;

	(void)name; (void)owner;
	t->gen++;
	t->registering = 0;
	t->registered = 0;
	g_dbus_connection_call(bus, WATCHER_NAME, WATCHER_PATH,
		"org.freedesktop.DBus.Properties", "Get",
		g_variant_new("(ss)", WATCHER_NAME,
			"IsStatusNotifierHostRegistered"),
		G_VARIANT_TYPE("(v)"), G_DBUS_CALL_FLAGS_NONE, -1, NULL,
		on_host_property, gen_ref(t));
}

static void on_watcher_vanished(GDBusConnection *bus, const char *name,
	gpointer data)
{
	struct tray *t = data;

	(void)bus; (void)name;
	t->gen++;
	if (t->registered)
		su_log("host lost: the StatusNotifierWatcher left the session bus; "
			"waiting for it");
	t->registering = 0;
	t->registered = 0;
	/* The first wait ended while this watcher had a registration
	 * waiting for its answer, which will not come now. */
	if (t->wait_over && !t->ever_registered)
		no_host(t);
}

static void on_host_registered(GDBusConnection *bus, const char *sender,
	const char *path, const char *iface, const char *signal,
	GVariant *params, gpointer data)
{
	(void)bus; (void)sender; (void)path; (void)iface; (void)signal;
	(void)params;
	host_found(data);
}

/* The first wait for a host is over. A registration still waiting for its
 * answer decides: no_host follows when it fails. */
static gboolean on_wait_over(gpointer data)
{
	struct tray *t = data;

	t->wait_id = 0;
	t->wait_over = 1;
	if (!t->registering)
		no_host(t);
	return G_SOURCE_REMOVE;
}

/* --- start and end --- */

/* The command line CMD as one string, for the log. */
static char *argv_text(char *const *cmd)
{
	return g_strjoinv(" ", (char **)cmd);
}

static char *cli_path(void)
{
	const char *v = g_getenv("SLACK_UPDATE_TRAY_CLI");

	return g_strdup(v != NULL && v[0] != '\0' ? v : SU_BINDIR "/slack-update");
}

static char *wrapper_path(void)
{
	const char *v = g_getenv("SLACK_UPDATE_TRAY_WRAPPER");

	return g_strdup(v != NULL && v[0] != '\0' ? v
		: SU_LIBEXECDIR "/slack-update/slack-update-terminal");
}

static void set_checking(struct tray *t, int on)
{
	t->checking = on;
	su_menu_set_enabled(t->menu, SU_MENU_CHECK, !on);
	su_menu_set_enabled(t->menu, SU_MENU_UPDATE, !on);
}

struct check_ref {
	struct tray *t;
	char *text;
};

static void on_check_exit(GPid pid, gint status, gpointer data)
{
	struct check_ref *r = data;

	if (WIFEXITED(status))
		su_log("check now: %s: exit %d", r->text, WEXITSTATUS(status));
	else if (WIFSIGNALED(status))
		su_log("check now: %s: killed by signal %d", r->text,
			WTERMSIG(status));
	else
		su_log("check now: %s: ended with status %d", r->text, status);
	g_spawn_close_pid(pid);
	set_checking(r->t, 0);
	g_free(r->text);
	g_free(r);
}

static void check_now(struct tray *t)
{
	char *cli = cli_path();
	char *argv[] = { cli, "check", NULL };
	char *text = argv_text(argv);
	GError *error = NULL;
	GPid pid;

	if (g_spawn_async(NULL, argv, NULL,
			G_SPAWN_DO_NOT_REAP_CHILD | G_SPAWN_SEARCH_PATH
			| G_SPAWN_STDOUT_TO_DEV_NULL
			| G_SPAWN_STDERR_TO_DEV_NULL,
			NULL, NULL, &pid, &error)) {
		struct check_ref *r = g_new(struct check_ref, 1);

		r->t = t;
		r->text = text;
		text = NULL;
		set_checking(t, 1);
		g_child_watch_add(pid, on_check_exit, r);
	} else {
		su_log("check now: %s: cannot start: %s", text, error->message);
		g_error_free(error);
	}
	g_free(text);
	g_free(cli);
}

static void run_in_terminal(const char *what, const char *verb)
{
	char *wrapper = wrapper_path();
	char *argv[] = { wrapper, (char *)verb, NULL };
	char *text = argv_text(argv);

	su_log("%s: %s: %s", what, text,
		su_terminal_launch(argv) == 0 ? "started" : "not started");
	g_free(text);
	g_free(wrapper);
}

static void on_menu(enum su_menu_item item, void *data)
{
	struct tray *t = data;

	switch (item) {
	case SU_MENU_CHECK:
		if (!t->checking)
			check_now(t);
		break;
	case SU_MENU_STATUS:
		run_in_terminal("show status", "status");
		break;
	case SU_MENU_UPDATE:
		if (!t->checking)
			run_in_terminal("update", t->run == SU_RUN_GOING
				? "attach" : "upgrade");
		break;
	}
}

static gboolean on_sigterm(gpointer data)
{
	quit(data, 0, "SIGTERM");
	return G_SOURCE_REMOVE;
}

static gboolean on_sigint(gpointer data)
{
	quit(data, 0, "SIGINT");
	return G_SOURCE_REMOVE;
}

static void on_bus_closed(GDBusConnection *bus, gboolean peer_vanished,
	GError *error, gpointer data)
{
	(void)bus; (void)peer_vanished; (void)error;
	quit(data, 0, "the session bus closed");
}

/* A whole number of seconds from the environment variable NAME, from 1 to
 * MAX_SECONDS; DEF when it is not set or not such a number (logged). */
static guint seconds_from_env(const char *name, guint def)
{
	const char *value = g_getenv(name);
	guint64 n;

	if (value == NULL)
		return def;
	if (!g_ascii_string_to_unsigned(value, 10, 1, MAX_SECONDS, &n, NULL)) {
		su_log("ignoring %s=%s: not a whole number of seconds from 1 "
			"to %u; using %u", name, value, MAX_SECONDS, def);
		return def;
	}
	return (guint)n;
}

/* The well-known name is ours: this is the tray of this user in this
 * session. */
static void on_name_acquired(GDBusConnection *bus, const char *name,
	gpointer data)
{
	struct tray *t = data;
	const char *run_dir = g_getenv("SLACK_UPDATE_TRAY_RUN_DIR");
	guint host_wait;

	(void)name;
	t->started = 1;
	su_log("slack-update-tray %s started", SU_VERSION);
	host_wait = seconds_from_env("SLACK_UPDATE_TRAY_HOST_WAIT", HOST_WAIT);
	t->read_every = seconds_from_env("SLACK_UPDATE_TRAY_READ_EVERY",
		READ_EVERY);

	/* libdbusmenu-glib exports the menu on the same shared connection. */
	t->menu = su_menu_new(MENU_PATH, on_menu, t);
	if (t->menu == NULL) {
		fprintf(stderr, "slack-update-tray: cannot export the menu\n");
		quit(t, 2, "cannot export the menu");
		return;
	}
	t->sni = su_sni_new(bus, MENU_PATH);
	if (t->sni == NULL) {
		fprintf(stderr, "slack-update-tray: cannot export the tray item\n");
		quit(t, 2, "cannot export the tray item");
		return;
	}

	t->state_dir = su_state_dir();
	if (t->state_dir != NULL)
		t->status_path = g_build_filename(t->state_dir, "status", NULL);
	t->run_dir = g_strdup(run_dir != NULL && run_dir[0] != '\0'
		? run_dir : RUN_DIR);
	read_state(t);
	if (t->state_dir != NULL) {
		t->state_monitor = watch_dir(t, t->state_dir, "status");
		t->user_exit_monitor = watch_dir(t, t->state_dir, "upgrade-exit");
		t->user_lock_monitor = watch_dir(t, t->state_dir, "upgrade.lock");
	}
	t->run_monitor = watch_dir(t, t->run_dir, "run-state");
	g_timeout_add(t->read_every * 1000, on_read_timer, t);

	t->wait_id = g_timeout_add(host_wait * 1000, on_wait_over, t);
	g_dbus_connection_signal_subscribe(bus, WATCHER_NAME, WATCHER_NAME,
		"StatusNotifierHostRegistered", WATCHER_PATH, NULL,
		G_DBUS_SIGNAL_FLAGS_NONE, on_host_registered, t, NULL);
	g_bus_watch_name_on_connection(bus, WATCHER_NAME,
		G_BUS_NAME_WATCHER_FLAGS_NONE, on_watcher_appeared,
		on_watcher_vanished, t, NULL);
}

static void on_name_lost(GDBusConnection *bus, const char *name,
	gpointer data)
{
	struct tray *t = data;

	(void)name;
	if (bus == NULL || g_dbus_connection_is_closed(bus)) {
		if (!t->started)
			fprintf(stderr, "slack-update-tray: the session bus closed\n");
		quit(t, 0, "the session bus closed");
	} else if (!t->started) {
		fprintf(stderr, "slack-update-tray: another tray of this user "
			"runs in this session\n");
		quit(t, 0, NULL);
	} else {
		quit(t, 0, "lost the name " TRAY_NAME);
	}
}

/* Local files only. With GVfs installed, the default GIO VFS starts the GVfs
 * daemon on the session bus for the first GFile, which the file monitors do
 * not need. The variable is put back afterwards, so that the programs the
 * tray starts do not inherit it. Before any thread is started. */
static void use_local_vfs(void)
{
	char *saved = g_strdup(g_getenv("GIO_USE_VFS"));

	g_setenv("GIO_USE_VFS", "local", TRUE);
	(void)g_vfs_get_default();
	if (saved != NULL)
		g_setenv("GIO_USE_VFS", saved, TRUE);
	else
		g_unsetenv("GIO_USE_VFS");
	g_free(saved);
}

static int run(void)
{
	struct tray t;
	GError *error = NULL;
	guint owner;

	memset(&t, 0, sizeof(t));
	use_local_vfs();
	t.bus = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, &error);
	if (t.bus == NULL) {
		fprintf(stderr, "slack-update-tray: no session bus: %s\n",
			error->message);
		g_error_free(error);
		return 2;
	}
	/* End by the main loop, not by the SIGTERM GDBus raises otherwise. */
	g_dbus_connection_set_exit_on_close(t.bus, FALSE);
	g_signal_connect(t.bus, "closed", G_CALLBACK(on_bus_closed), &t);

	t.loop = g_main_loop_new(NULL, FALSE);
	g_unix_signal_add(SIGTERM, on_sigterm, &t);
	g_unix_signal_add(SIGINT, on_sigint, &t);
	owner = g_bus_own_name_on_connection(t.bus, TRAY_NAME,
		G_BUS_NAME_OWNER_FLAGS_DO_NOT_QUEUE, on_name_acquired,
		on_name_lost, &t, NULL);
	g_main_loop_run(t.loop);

	if (t.started && t.end != NULL)
		su_log("ended: %s", t.end);
	g_bus_unown_name(owner);
	if (t.state_monitor != NULL)
		g_object_unref(t.state_monitor);
	if (t.run_monitor != NULL)
		g_object_unref(t.run_monitor);
	if (t.user_exit_monitor != NULL)
		g_object_unref(t.user_exit_monitor);
	if (t.user_lock_monitor != NULL)
		g_object_unref(t.user_lock_monitor);
	g_free(t.status_path);
	g_free(t.state_dir);
	g_free(t.run_dir);
	g_main_loop_unref(t.loop);
	g_object_unref(t.bus);
	return t.exit_code;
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
