#!/usr/bin/env python3
#
# Runs a command on a real pseudo-terminal, as its controlling terminal, and
# types into it: "pty-drive.py TRANSCRIPT LIMIT [EXPECT SEND]... -- COMMAND...".
# Each SEND is typed once the text EXPECT has appeared after the previous
# match; "^@" in SEND types a NUL byte, which an argument cannot hold.
# Everything the terminal showed is written to TRANSCRIPT. Exits with
# the code of COMMAND, 124 when it is still running after LIMIT seconds, or 77
# when this host has no usable pseudo-terminal.
#
# Copyright (C) 2026 Pablo Romano Gómez
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program.  If not, see <https://www.gnu.org/licenses/>.

import os
import pty
import select
import signal
import sys
import time


def main(argv):
    split = argv.index("--")
    transcript, limit = argv[1], float(argv[2])
    words = argv[3:split]
    command = argv[split + 1:]
    steps = [(words[i].encode(), words[i + 1].encode().replace(b"^@", b"\0"))
             for i in range(0, len(words), 2)]

    try:
        pid, master = pty.fork()
    except OSError as error:
        print(f"pty-drive: no usable pseudo-terminal: {error}", file=sys.stderr)
        return 77
    if pid == 0:
        os.execvp(command[0], command)

    deadline = time.monotonic() + limit
    shown = b""
    position = 0
    status = None
    while True:
        if time.monotonic() > deadline:
            os.killpg(pid, signal.SIGKILL)
            os.waitpid(pid, 0)
            with open(transcript, "wb") as out:
                out.write(shown)
            return 124
        ready, _, _ = select.select([master], [], [], 0.05)
        if ready:
            try:
                data = os.read(master, 65536)
            except OSError:
                data = b""
            if not data:
                break
            shown += data
            while steps:
                found = shown.find(steps[0][0], position)
                if found < 0:
                    break
                position = found + len(steps[0][0])
                keys = steps.pop(0)[1]
                while keys:
                    keys = keys[os.write(master, keys):]
        elif status is None:
            done, code = os.waitpid(pid, os.WNOHANG)
            if done:
                status = code
        else:
            # The command has ended and the terminal has nothing more to show.
            break
    if status is None:
        _, status = os.waitpid(pid, 0)
    with open(transcript, "wb") as out:
        out.write(shown)
    return os.waitstatus_to_exitcode(status)


if __name__ == "__main__":
    sys.exit(main(sys.argv))
