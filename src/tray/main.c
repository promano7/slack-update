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

#include <stdio.h>
#include <string.h>
#include <unistd.h>

#ifndef SU_VERSION
#define SU_VERSION "unknown"
#endif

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
	return 0;
}
