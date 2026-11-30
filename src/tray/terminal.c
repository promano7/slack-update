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

#include "terminal.h"
#include "log.h"

#include <gio/gio.h>
#include <glib.h>
#include <string.h>

#define CINNAMON_SCHEMA "org.cinnamon.desktop.default-applications.terminal"

static const struct {
	const char *program;
	const char *flag;
} known[] = {
	{ "gnome-terminal", "--" },
	{ "konsole", "-e" },
	{ "xfce4-terminal", "-x" },
	{ "xterm", "-e" },
	{ "urxvt", "-e" },
	{ "rxvt", "-e" },
};

char *su_gsettings_get(const char *schema, const char *key)
{
	GSettingsSchemaSource *src = g_settings_schema_source_get_default();
	GSettingsSchema *sch;
	GSettings *settings;
	char *value = NULL;

	if (src == NULL)
		return NULL;
	sch = g_settings_schema_source_lookup(src, schema, TRUE);
	if (sch == NULL)
		return NULL;
	if (g_settings_schema_has_key(sch, key)) {
		settings = g_settings_new_full(sch, NULL, NULL);
		value = g_settings_get_string(settings, key);
		g_object_unref(settings);
	}
	g_settings_schema_unref(sch);
	return value;
}

static const char *flag_of(const char *program)
{
	char *base = g_path_get_basename(program);
	const char *flag = NULL;
	size_t i;

	for (i = 0; i < G_N_ELEMENTS(known); i++)
		if (strcmp(known[i].program, base) == 0)
			flag = known[i].flag;
	g_free(base);
	return flag;
}

/* The argv for VALUE (a shell-quoted program and its words) and ARG (the
 * argument before the command, or NULL or empty for the table), or NULL with
 * *why. */
static char **build(const char *value, const char *arg, char *const *cmd,
		    const char **why)
{
	char **words = NULL, **argw = NULL, **out;
	GPtrArray *a;
	char *found;
	const char *flag = NULL;
	int i;

	if (value == NULL || *value == '\0' ||
	    !g_shell_parse_argv(value, NULL, &words, NULL) || words == NULL ||
	    words[0] == NULL) {
		g_strfreev(words);
		*why = "the terminal setting is empty or cannot be read";
		return NULL;
	}
	if (arg != NULL && *arg != '\0') {
		if (!g_shell_parse_argv(arg, NULL, &argw, NULL)) {
			g_strfreev(words);
			*why = "the terminal argument cannot be read";
			return NULL;
		}
	} else {
		flag = flag_of(words[0]);
		if (flag == NULL) {
			g_strfreev(words);
			*why = "the terminal is not in the table of known terminals";
			return NULL;
		}
	}
	found = g_find_program_in_path(words[0]);
	if (found == NULL) {
		g_strfreev(words);
		g_strfreev(argw);
		*why = "the terminal program is not found in PATH";
		return NULL;
	}
	g_free(found);
	a = g_ptr_array_new();
	for (i = 0; words[i] != NULL; i++)
		g_ptr_array_add(a, g_strdup(words[i]));
	for (i = 0; argw != NULL && argw[i] != NULL; i++)
		g_ptr_array_add(a, g_strdup(argw[i]));
	if (flag != NULL)
		g_ptr_array_add(a, g_strdup(flag));
	for (i = 0; cmd[i] != NULL; i++)
		g_ptr_array_add(a, g_strdup(cmd[i]));
	g_ptr_array_add(a, NULL);
	g_strfreev(words);
	g_strfreev(argw);
	out = (char **)g_ptr_array_free(a, FALSE);
	return out;
}

/* A list of directories: the first one, then the colon list. */
static char **dirs(const char *home_var, const char *home_default,
		   const char *list_var, const char *list_default)
{
	GPtrArray *a = g_ptr_array_new();
	const char *h = g_getenv(home_var);
	const char *l = g_getenv(list_var);
	char **parts;
	int i;

	if (h != NULL && *h == '/')
		g_ptr_array_add(a, g_strdup(h));
	else if (g_getenv("HOME") != NULL)
		g_ptr_array_add(a, g_build_filename(g_getenv("HOME"),
						    home_default, NULL));
	if (l == NULL || *l == '\0')
		l = list_default;
	parts = g_strsplit(l, ":", -1);
	for (i = 0; parts[i] != NULL; i++)
		if (*parts[i] == '/')
			g_ptr_array_add(a, g_strdup(parts[i]));
	g_strfreev(parts);
	g_ptr_array_add(a, NULL);
	return (char **)g_ptr_array_free(a, FALSE);
}

static char **config_dirs(void)
{
	return dirs("XDG_CONFIG_HOME", ".config", "XDG_CONFIG_DIRS", "/etc/xdg");
}

static char **data_dirs(void)
{
	return dirs("XDG_DATA_HOME", ".local/share", "XDG_DATA_DIRS",
		    "/usr/local/share:/usr/share");
}

/* Value of KEY in GROUP of RELPATH under the first directory that has a
 * non-empty one. HEADER is put before the file when it has no group. */
static char *key_from(char **list, const char *relpath, const char *header,
		      const char *group, const char *key)
{
	int i;

	for (i = 0; list[i] != NULL; i++) {
		char *path = g_build_filename(list[i], relpath, NULL);
		char *text = NULL, *full;
		GKeyFile *kf;
		char *value = NULL;

		if (!g_file_get_contents(path, &text, NULL, NULL)) {
			g_free(path);
			continue;
		}
		full = g_strconcat(header, text, NULL);
		kf = g_key_file_new();
		if (g_key_file_load_from_data(kf, full, -1, G_KEY_FILE_NONE, NULL))
			value = g_key_file_get_string(kf, group, key, NULL);
		g_key_file_free(kf);
		g_free(full);
		g_free(text);
		g_free(path);
		if (value != NULL && *value != '\0')
			return value;
		g_free(value);
	}
	return NULL;
}

static char **for_cinnamon(su_gsettings_get_fn get, char *const *cmd,
			   const char **why)
{
	char *exec = get(CINNAMON_SCHEMA, "exec");
	char *arg = get(CINNAMON_SCHEMA, "exec-arg");
	char **argv = build(exec, arg, cmd, why);

	g_free(exec);
	g_free(arg);
	return argv;
}

static char **for_kde(char *const *cmd, const char **why)
{
	char **list = config_dirs();
	char *value = key_from(list, "kdeglobals", "", "General",
			       "TerminalApplication");
	char **argv = build(value != NULL ? value : "konsole", NULL, cmd, why);

	g_free(value);
	g_strfreev(list);
	return argv;
}

static char **for_xfce(char *const *cmd, const char **why)
{
	char **clist = config_dirs(), **dlist = data_dirs();
	char *name = key_from(clist, "xfce4/helpers.rc", "[Default]\n", "Default",
			      "TerminalEmulator");
	char *rel, *bins, **argv = NULL;
	char *program = NULL;
	int i;

	if (name == NULL)
		name = g_strdup("xfce4-terminal");
	rel = g_strconcat("xfce4/helpers/", name, ".desktop", NULL);
	bins = key_from(dlist, rel, "", "Desktop Entry", "X-XFCE-Binaries");
	if (bins != NULL) {
		char **parts = g_strsplit(bins, ";", -1);

		for (i = 0; parts[i] != NULL && program == NULL; i++) {
			char *p;

			if (*parts[i] == '\0')
				continue;
			p = g_find_program_in_path(parts[i]);
			if (p != NULL)
				program = g_strdup(parts[i]);
			g_free(p);
		}
		g_strfreev(parts);
		if (program == NULL)
			*why = "no program of the Xfce helper is found in PATH";
		else
			argv = build(program, NULL, cmd, why);
	} else {
		argv = build(name, NULL, cmd, why);
	}
	g_free(program);
	g_free(bins);
	g_free(rel);
	g_free(name);
	g_strfreev(clist);
	g_strfreev(dlist);
	return argv;
}

static char **xterm_argv(char *const *cmd)
{
	GPtrArray *a = g_ptr_array_new();
	int i;

	g_ptr_array_add(a, g_strdup("xterm"));
	g_ptr_array_add(a, g_strdup("-e"));
	for (i = 0; cmd[i] != NULL; i++)
		g_ptr_array_add(a, g_strdup(cmd[i]));
	g_ptr_array_add(a, NULL);
	return (char **)g_ptr_array_free(a, FALSE);
}

char **su_terminal_argv(const char *desktop, su_gsettings_get_fn get,
			char *const *cmd, const char **why)
{
	char **entries, **argv = NULL;
	const char *reason = "the desktop is not known";
	int i;

	if (desktop != NULL && *desktop != '\0') {
		entries = g_strsplit(desktop, ":", -1);
		for (i = 0; entries[i] != NULL; i++) {
			if (strcmp(entries[i], "X-Cinnamon") == 0) {
				argv = for_cinnamon(get, cmd, &reason);
				break;
			} else if (strcmp(entries[i], "KDE") == 0) {
				argv = for_kde(cmd, &reason);
				break;
			} else if (strcmp(entries[i], "XFCE") == 0) {
				argv = for_xfce(cmd, &reason);
				break;
			}
		}
		g_strfreev(entries);
	} else {
		reason = "XDG_CURRENT_DESKTOP is not set";
	}
	if (argv != NULL) {
		if (why != NULL)
			*why = NULL;
		return argv;
	}
	if (why != NULL)
		*why = reason;
	return xterm_argv(cmd);
}

static int spawn(char **argv, GError **error)
{
	return g_spawn_async(NULL, argv, NULL, G_SPAWN_SEARCH_PATH, NULL, NULL,
			     NULL, error);
}

int su_terminal_launch(char *const *cmd)
{
	const char *why = NULL;
	char **argv = su_terminal_argv(g_getenv("XDG_CURRENT_DESKTOP"),
				       su_gsettings_get, cmd, &why);
	GError *error = NULL;
	int ok;

	if (why != NULL)
		su_log("terminal: using xterm, because %s", why);
	ok = spawn(argv, &error);
	if (!ok && why == NULL) {
		su_log("terminal: cannot start %s: %s; using xterm", argv[0],
		       error->message);
		g_clear_error(&error);
		g_strfreev(argv);
		argv = xterm_argv(cmd);
		ok = spawn(argv, &error);
	}
	if (!ok)
		su_log("terminal: cannot start %s: %s", argv[0], error->message);
	g_clear_error(&error);
	g_strfreev(argv);
	return ok ? 0 : -1;
}
