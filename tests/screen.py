#!/usr/bin/env python3
"""Runs a command in a terminal of COLSxROWS and prints what a person would see, partway and at the end.
Usage: screen.py COLS ROWS SNAPSHOT_SECONDS COMMAND..."""
import fcntl, os, pty, re, select, struct, sys, termios, time

cols, rows, snap = int(sys.argv[1]), int(sys.argv[2]), float(sys.argv[3])
pid, fd = pty.fork()
if pid == 0:
    time.sleep(0.2)  # let the parent set the size first
    for k in ("CI", "NO_COLOR", "FORCE_COLOR", "GITHUB_ACTIONS"): os.environ.pop(k, None)
    os.environ["TERM"] = "xterm-256color"
    os.execvp(sys.argv[4], sys.argv[4:])
fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))

lines, y, x, wrapped = [""], 0, 0, 0
def feed(text):
    global y, x, wrapped
    for t in re.findall(r"\x1b\[[0-9;]*[A-Za-z]|\r|\n|[^\x1b\r\n]+", text):
        if t == "\r": x = 0
        elif t == "\n":
            y += 1
            while len(lines) <= y: lines.append("")
        elif t[0] == "\x1b":
            n = t[2:-1]
            if t[-1] == "A": y = max(0, y - int(n or 1))
            elif t[-1] == "K": lines[y] = lines[y][:x]
            elif t[-1] == "J": del lines[y + 1:]; lines[y] = lines[y][:x]
        else:
            lines[y] = lines[y][:x].ljust(x) + t + lines[y][x + len(t):]
            x += len(t)
            if x > cols: wrapped += 1

def show(title):
    print(f"--- {title}")
    print("\n".join(l.rstrip() for l in lines).rstrip())

raw, start, shown = b"", time.time(), False
while True:
    if select.select([fd], [], [], 0.05)[0]:
        try: chunk = os.read(fd, 65536)
        except OSError: break
        if not chunk: break
        raw += chunk
        cut = raw.rfind(b"\n") + 1  # whole lines only, so no character is split
        feed(raw[:cut].decode()); raw = raw[cut:]
    if not shown and time.time() - start > snap: show(f"after {snap}s"); shown = True
feed(raw.decode())
code = os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1])
show("end"); print(f"--- exit {code}, lines too long: {wrapped}")
