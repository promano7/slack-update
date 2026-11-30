/*
 * tests of the terminal of the tray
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

#define _DEFAULT_SOURCE
#define _POSIX_C_SOURCE 200809L

#include "../../src/tray/terminal.h"
#include "../../src/tray/log.h"

#include <glib.h>
#include <glib/gstdio.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static int n_tests, n_failed;
static char *dir;

static void ok(int cond, const char *text)
{
	n_tests++;
	if (!cond)
		n_failed++;
	printf("%s %d - %s\n", cond ? "ok" : "not ok", n_tests, text);
}

static char *path_of(const char *rel)
{
	return g_build_filename(dir, rel, NULL);
}

static void put(const char *rel, const char *content, int mode)
{
	char *p = path_of(rel);
	char *d = g_path_get_dirname(p);

	g_mkdir_with_parents(d, 0755);
	if (!g_file_set_contents(p, content, -1, NULL))
		exit(1);
	chmod(p, mode);
	g_free(d);
	g_free(p);
}

static void rm(const char *rel)
{
	char *p = path_of(rel);

	g_remove(p);
	g_free(p);
}

static void make_bin(void)
{
	static const char *names[] = { "gnome-terminal", "konsole",
		"xfce4-terminal", "xterm", "urxvt" };
	size_t i;
	char rel[64];

	for (i = 0; i < G_N_ELEMENTS(names); i++) {
		snprintf(rel, sizeof(rel), "bin/%s", names[i]);
		put(rel, "", 0755);
	}
}

/* Fresh fixture: every XDG directory empty, PATH is bin/. */
static void reset(const char *desktop)
{
	char *cmd = g_strdup_printf("/bin/rm -rf '%s/cfg' '%s/cfg2' '%s/data' '%s/data2'",
				    dir, dir, dir, dir);
	char *p;

	if (system(cmd) != 0)
		exit(1);
	g_free(cmd);
	p = path_of("cfg");
	g_setenv("XDG_CONFIG_HOME", p, TRUE);
	g_free(p);
	p = path_of("cfg2");
	g_setenv("XDG_CONFIG_DIRS", p, TRUE);
	g_free(p);
	p = path_of("data");
	g_setenv("XDG_DATA_HOME", p, TRUE);
	g_free(p);
	p = path_of("data2");
	g_setenv("XDG_DATA_DIRS", p, TRUE);
	g_free(p);
	p = path_of("bin");
	g_setenv("PATH", p, TRUE);
	g_free(p);
	if (desktop != NULL)
		g_setenv("XDG_CURRENT_DESKTOP", desktop, TRUE);
	else
		g_unsetenv("XDG_CURRENT_DESKTOP");
}

static char *fake_exec_arg;
static char *fake_exec;

static char *fake_get(const char *schema, const char *key)
{
	if (strcmp(schema, "org.cinnamon.desktop.default-applications.terminal") != 0)
		return NULL;
	if (strcmp(key, "exec") == 0)
		return fake_exec ? g_strdup(fake_exec) : NULL;
	if (strcmp(key, "exec-arg") == 0)
		return fake_exec_arg ? g_strdup(fake_exec_arg) : NULL;
	return NULL;
}

static char *const cmd[] = { "/x/wrapper", "upgrade", NULL };

/* Check the argv for the desktop against the expected line, one space
 * between words; WHY says whether a reason is expected. */
static void expect(const char *desktop, const char *expected, int why,
		   const char *text)
{
	const char *reason = (const char *)1;
	char **argv = su_terminal_argv(desktop, fake_get, cmd, &reason);
	char *joined = argv ? g_strjoinv(" ", argv) : g_strdup("(null)");
	const char *want = expected;
	ok(argv != NULL && strcmp(joined, want) == 0 &&
	   (why ? reason != NULL && *reason != '\0' : reason == NULL), text);
	if (argv == NULL || strcmp(joined, want) != 0)
		printf("# got '%s' want '%s' reason %s\n", joined, want,
		       reason ? reason : "(none)");
	g_free(joined);
	g_strfreev(argv);
}

static char *slurp(const char *rel)
{
	char *p = path_of(rel), *text = NULL;

	if (!g_file_get_contents(p, &text, NULL, NULL))
		text = NULL;
	g_free(p);
	return text;
}

/* Wait up to about 4 s for a file with at least one byte. */
static char *wait_for(const char *rel)
{
	int i;
	char *t;

	for (i = 0; i < 80; i++) {
		t = slurp(rel);
		if (t != NULL && *t != '\0' && t[strlen(t) - 1] == '\n')
			return t;
		g_free(t);
		g_usleep(50000);
	}
	return NULL;
}

static const char *script =
	"#!/bin/sh\n"
	"PATH=/bin:/usr/bin\n"
	"for a in \"$@\"; do printf '%s\\n' \"$a\"; done > \"$OUT.tmp\"\n"
	"mv \"$OUT.tmp\" \"$OUT\"\n";

static char *xterm_script(void)
{
	return g_strdup("#!/bin/sh\nPATH=/bin:/usr/bin\nfor a in \"$@\"; do printf '%s\\n' \"$a\"; done > \"$OUT.tmp\"\n"
			"printf 'xterm\\n' >> \"$OUT.tmp\"\nmv \"$OUT.tmp\" \"$OUT\"\n");
}

int main(void)
{
	char tmpl[] = "/tmp/test-terminal-XXXXXX";
	char *t, *log, *shell;
	int r;

	if (mkdtemp(tmpl) == NULL)
		return 1;
	dir = g_strdup(tmpl);
	log = path_of("tray.log");
	su_log_set_path(log);
	make_bin();
	printf("TAP version 13\n");

	/* Cinnamon */
	reset("X-Cinnamon");
	fake_exec = "gnome-terminal";
	fake_exec_arg = "--";
	expect("X-Cinnamon", "gnome-terminal -- /x/wrapper upgrade", 0,
	       "Cinnamon uses the program and the argument of the settings");
	expect("X-Cinnamon:GNOME", "gnome-terminal -- /x/wrapper upgrade", 0,
	       "X-Cinnamon:GNOME is the same, the first matching entry");
	expect("GNOME:X-Cinnamon", "gnome-terminal -- /x/wrapper upgrade", 0,
	       "the matching entry need not be the first word");
	fake_exec = "xterm";
	fake_exec_arg = "";
	expect("X-Cinnamon", "xterm -e /x/wrapper upgrade", 0,
	       "an empty exec-arg takes the flag from the table");
	fake_exec = "gnome-terminal --profile x";
	fake_exec_arg = "--";
	expect("X-Cinnamon", "gnome-terminal --profile x -- /x/wrapper upgrade", 0,
	       "a value with more words keeps them before the argument");
	fake_exec = NULL;
	fake_exec_arg = NULL;
	expect("X-Cinnamon", "xterm -e /x/wrapper upgrade", 1,
	       "settings that are missing give xterm and a reason");

	/* KDE */
	reset("KDE");
	expect("KDE", "konsole -e /x/wrapper upgrade", 0,
	       "KDE without kdeglobals uses konsole");
	put("cfg/kdeglobals", "[General]\nTerminalApplication=konsole --profile Root\n", 0644);
	expect("KDE", "konsole --profile Root -e /x/wrapper upgrade", 0,
	       "KDE keeps the words before the argument");
	put("cfg/kdeglobals", "[General]\nTerminalApplication=/usr/bin/konsole\n", 0644);
	put("cfg/kdeglobals", "[General]\nTerminalApplication=/nonexistent/konsole\n", 0644);
	expect("KDE", "xterm -e /x/wrapper upgrade", 1,
	       "an absolute program that does not exist gives xterm");
	put("bin/abs/konsole", "", 0755);
	{
		char *abs = path_of("bin/abs/konsole");
		char *line = g_strdup_printf("[General]\nTerminalApplication=%s\n", abs);
		char *want = g_strdup_printf("%s -e /x/wrapper upgrade", abs);

		put("cfg/kdeglobals", line, 0644);
		expect("KDE", want, 0, "an absolute program is used as it is");
		g_free(abs);
		g_free(line);
		g_free(want);
	}
	put("cfg/kdeglobals", "[General]\nTerminalApplication=\n", 0644);
	expect("KDE", "konsole -e /x/wrapper upgrade", 0,
	       "an empty TerminalApplication means konsole");
	rm("cfg/kdeglobals");
	put("cfg2/kdeglobals", "[General]\nTerminalApplication=xterm\n", 0644);
	expect("KDE", "xterm -e /x/wrapper upgrade", 0,
	       "kdeglobals in XDG_CONFIG_DIRS is read");
	put("cfg2/kdeglobals", "[General]\nTerminalApplication=alacritty\n", 0644);
	put("bin/alacritty", "", 0755);
	expect("KDE", "xterm -e /x/wrapper upgrade", 1,
	       "a terminal that is not in the table gives xterm and a reason");
	rm("cfg2/kdeglobals");
	rm("bin/konsole");
	expect("KDE", "xterm -e /x/wrapper upgrade", 1,
	       "a terminal that is not in PATH gives xterm and a reason");
	put("bin/konsole", "", 0755);

	/* Xfce */
	reset("XFCE");
	expect("XFCE", "xfce4-terminal -x /x/wrapper upgrade", 0,
	       "Xfce without helpers.rc uses xfce4-terminal");
	put("cfg/xfce4/helpers.rc", "TerminalEmulator=urxvt\n", 0644);
	expect("XFCE", "urxvt -e /x/wrapper upgrade", 0,
	       "a helper without a helper file is the program itself");
	put("cfg/xfce4/helpers.rc", "TerminalEmulator=custom\n", 0644);
	put("data2/xfce4/helpers/custom.desktop",
	    "[Desktop Entry]\nX-XFCE-Binaries=nothere;xterm;\n", 0644);
	expect("XFCE", "xterm -e /x/wrapper upgrade", 0,
	       "a helper file gives the first binary found in PATH");
	put("data2/xfce4/helpers/custom.desktop",
	    "[Desktop Entry]\nX-XFCE-Binaries=nothere;\n", 0644);
	expect("XFCE", "xterm -e /x/wrapper upgrade", 1,
	       "a helper with no binary found gives xterm and a reason");

	/* other fallbacks */
	reset(NULL);
	expect(NULL, "xterm -e /x/wrapper upgrade", 1,
	       "XDG_CURRENT_DESKTOP unset gives xterm and a reason");
	expect("GNOME", "xterm -e /x/wrapper upgrade", 1,
	       "GNOME gives xterm and a reason");

	/* the real reader */
	t = su_gsettings_get("no.such.schema.slack-update-test", "exec");
	ok(t == NULL, "a schema that does not exist gives NULL");
	g_free(t);

	/* launching */
	reset("KDE");
	g_setenv("HOME", dir, TRUE);
	t = path_of("out");
	g_setenv("OUT", t, TRUE);
	g_free(t);
	put("bin/konsole", script, 0755);
	shell = xterm_script();
	put("bin/xterm", shell, 0755);
	g_free(shell);
	r = su_terminal_launch(cmd);
	t = wait_for("out");
	ok(r == 0 && t != NULL && strcmp(t, "-e\n/x/wrapper\nupgrade\n") == 0,
	   "the launch runs konsole with -e and the command");
	g_free(t);

	rm("out");
	put("bin/konsole", script, 0644);
	r = su_terminal_launch(cmd);
	t = wait_for("out");
	ok(r == 0 && t != NULL && strcmp(t, "-e\n/x/wrapper\nupgrade\nxterm\n") == 0,
	   "a konsole that cannot run is replaced by xterm");
	g_free(t);
	t = slurp("tray.log");
	ok(t != NULL && strstr(t, "terminal: using xterm, because the terminal program is not found in PATH") != NULL,
	   "the log names the reason of the fallback");
	g_free(t);

	/* a konsole that is found but whose exec fails: it is a spawn error */
	rm("out");
	put("bin/konsole", "#!/nonexistent/interpreter\n", 0755);
	r = su_terminal_launch(cmd);
	t = wait_for("out");
	ok(r == 0 && t != NULL && strstr(t, "xterm") != NULL,
	   "a spawn error of the terminal starts xterm");
	g_free(t);
	t = slurp("tray.log");
	ok(t != NULL && strstr(t, "terminal: cannot start konsole") != NULL,
	   "the log has the spawn error");
	g_free(t);

	/* neither */
	put("bin/xterm", "", 0644);
	put("bin/konsole", "", 0644);
	r = su_terminal_launch(cmd);
	ok(r == -1, "without a terminal and without xterm the launch gives -1");
	t = slurp("tray.log");
	ok(t != NULL && strstr(t, "terminal: cannot start xterm") != NULL,
	   "the log has the error of xterm");
	g_free(t);

	printf("1..%d\n", n_tests);
	shell = g_strdup_printf("/bin/rm -rf '%s'", dir);
	if (system(shell) != 0)
		return 1;
	g_free(shell);
	g_free(log);
	g_free(dir);
	return n_failed ? 1 : 0;
}
