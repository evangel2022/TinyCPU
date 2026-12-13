#!/usr/bin/env python3
"""TinyCPU - capture the settled TUI screen for documentation.

HOW IT WORKS
    The TUI is driven through a real pseudo-terminal (pty.fork), which is what
    makes keystrokes actually reach the program: the Linux TUI reads keys from
    its own controlling terminal, so piping keys into a wrapper does not work
    reliably.

    The TUI repaints by writing ESC[2J (clear) followed by ESC[1;1H and the
    whole screen, so the recording splits cleanly into one block per repaint.
    The LAST block containing a tab bar is the screen the user ends up looking
    at, and that is what gets written out.

WHY ONLY THE LINUX BINARY
    The Windows build renders its configured export target - an absolute host
    directory path - on the Export page. The leak was fixed at the source;
    this script still captures Linux for a consistent, leak-free set. Linux uses
    the relative name "tinycpu-report.txt", so all six pages are captured from
    the SAME Linux binary for a consistent, leak-free set.

WHAT IT DOES NOT DO
    It does not modify the executable, the system, or any captured evidence.
    It reads a pty and writes plain text.

USAGE
    capture_tui.py <exe> <rows> <cols> <keys> <settle> <outfile>
"""
import os
import pty
import re
import select
import sys
import time

ANSI = re.compile(rb'\x1b\[[0-9;?]*[A-Za-z]')


def drive(exe, rows, cols, keys, settle):
    """Run the TUI in a pty, send keys once it is up, and return the bytes."""
    pid, fd = pty.fork()
    if pid == 0:                                    # child
        os.execv('/bin/bash',
                 ['/bin/bash', '-c',
                  'stty rows %d cols %d; exec %s' % (rows, cols, exe)])

    buf = b''
    start = time.time()
    sent_keys = False
    sent_quit = False
    t_keys = 1.6
    t_quit = t_keys + settle

    while True:
        elapsed = time.time() - start
        if elapsed > t_quit + 8:
            break
        r, _, _ = select.select([fd], [], [], 0.15)
        if r:
            try:
                chunk = os.read(fd, 65536)
            except OSError:
                break
            if not chunk:
                break
            buf += chunk
        if not sent_keys and elapsed >= t_keys:
            if keys:
                os.write(fd, keys.encode())
            sent_keys = True
        if not sent_quit and elapsed >= t_quit:
            try:
                os.write(fd, b'q')
            except OSError:
                pass
            sent_quit = True
            # give it a moment to restore the terminal, then stop reading
            time.sleep(0.4)
            break

    try:
        os.close(fd)
    except OSError:
        pass
    try:
        os.waitpid(pid, os.WNOHANG)
    except OSError:
        pass
    return buf


def settle_screen(raw):
    """Return the last painted frame, escape-stripped."""
    blocks = raw.split(b'\x1b[2J')
    chosen = b''
    for b in blocks:
        if b'Overview1' in b:                        # a real full repaint
            chosen = b
    if not chosen:
        chosen = blocks[-1]

    # Strip colour/cursor escapes entirely - converting them to newlines
    # shreds the layout, which is wrong: they position within a line.
    text = ANSI.sub(b'', chosen).decode('utf-8', 'replace')
    lines = [ln.rstrip() for ln in text.replace('\r', '\n').split('\n')]
    return [ln for ln in lines if ln.strip()]


def main():
    exe, rows, cols, keys, settle, out = sys.argv[1:7]
    raw = drive(exe, int(rows), int(cols), keys, float(settle))
    lines = settle_screen(raw)
    with open(out, 'w', encoding='utf-8', newline='\n') as fh:
        fh.write('\n'.join(lines) + '\n')
    print('  %-18s %d lines' % (os.path.basename(out), len(lines)))


if __name__ == '__main__':
    main()
