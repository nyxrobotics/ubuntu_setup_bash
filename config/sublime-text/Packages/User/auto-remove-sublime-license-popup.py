# -*- coding: utf-8 -*-
"""Automatically close Sublime Text's unregistered / license reminder popup.

Sublime Text 4 (Build 4xxx) shows a GTK modal dialog from the main
sublime_text process when saving a file in an unregistered install.
This plugin polls for extra top-level windows owned by Sublime Text and
closes any that are not a normal editor window (identified by the
" - Sublime Text" title suffix). It also closes the legacy ST3 popup.

Works on both Python 2.6 (ST2) and Python 3 (ST3/ST4) plugin hosts.
Requires `wmctrl` (installed by modules/core/sublimetext.sh).
"""

from __future__ import print_function

import subprocess
import sys
import threading
import time

import sublime
import sublime_plugin

MAIN_TITLE_MARKER = " - Sublime Text"
POLL_INTERVAL = 1.0
MIN_WINDOW_SIZE = 50


def _decode(data):
    if isinstance(data, bytes):
        return data.decode("utf-8", "replace")
    return data


def _run(args):
    """Run a command and return stdout as text, or '' on failure."""
    try:
        if sys.version_info[0] >= 3:
            proc = subprocess.Popen(
                args,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
            )
        else:
            proc = subprocess.Popen(
                args,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
            )
        out, _err = proc.communicate()
        return _decode(out or "")
    except Exception:
        return ""


def _sublime_pids():
    pids = set()
    out = _run(["pgrep", "-x", "sublime_text"])
    for token in out.split():
        if token.isdigit():
            pids.add(token)
    return pids


def _close_extra_windows():
    pids = _sublime_pids()
    if not pids:
        return
    out = _run(["wmctrl", "-lpG"])
    if not out:
        return
    for line in out.splitlines():
        # wmctrl -lpG format:
        # <id> <desktop> <pid> <x> <y> <w> <h> <host> [title...]
        # The license popup has an empty title, so the title field may be absent.
        parts = line.split(None, 8)
        if len(parts) < 8:
            continue
        wid, _desktop, pid = parts[0], parts[1], parts[2]
        if pid not in pids:
            continue
        try:
            width = int(parts[5])
            height = int(parts[6])
        except ValueError:
            continue
        # Skip Sublime's tiny hidden/splash helper windows.
        if width < MIN_WINDOW_SIZE or height < MIN_WINDOW_SIZE:
            continue
        title = parts[8].strip() if len(parts) > 8 else ""
        # Normal editor windows always end with " - Sublime Text..."
        if MAIN_TITLE_MARKER in title:
            continue
        # Extra window owned by Sublime (license reminder / popup dialog).
        _run(["wmctrl", "-i", "-c", wid])


def _poller():
    while True:
        try:
            _close_extra_windows()
        except Exception:
            pass
        time.sleep(POLL_INTERVAL)


def _start_once():
    if getattr(_start_once, "_started", False):
        return
    _start_once._started = True
    daemon = threading.Thread(target=_poller)
    if hasattr(daemon, "daemon"):
        daemon.daemon = True
    try:
        daemon.daemon = True
    except Exception:
        pass
    daemon.start()


def plugin_loaded():
    _start_once()


if int(sublime.version()) < 3000:
    # ST2 has no plugin_loaded(); start immediately.
    _start_once()


class LicensePopupCleaner(sublime_plugin.EventListener):
    def on_post_save(self, view):
        _close_extra_windows()

    def on_post_save_async(self, view):
        _close_extra_windows()

    def on_activated_async(self, view):
        _close_extra_windows()
