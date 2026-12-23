# -*- coding: utf-8 -*-
"""Automatically close Sublime Text's unregistered / license reminder popup.

Sublime Text 4 shows a GTK modal dialog from the main sublime_text process
when saving a file in an unregistered install (titleless, type DIALOG).
This plugin polls for extra top-level windows owned by Sublime Text and
closes titleless ones (normal editor windows end with " - Sublime Text").

Uses xdotool; requires Sublime Text to run on X11/XWayland (GDK_BACKEND=x11),
installed by modules/core/sublimetext.sh.
"""

from __future__ import print_function

import subprocess
import sys
import threading
import time

import sublime
import sublime_plugin

MAIN_TITLE_MARKER = " - Sublime Text"
POLL_INTERVAL = 0.5
BURST_DURATION = 1.5
BURST_INTERVAL = 0.02
MIN_WINDOW_SIZE = 50

_CLOSE_LOCK = threading.Lock()


def _decode(data):
    if isinstance(data, bytes):
        return data.decode("utf-8", "replace")
    return data


def _run(args):
    """Run a command and return stdout as text, or '' on failure."""
    try:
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


def _window_size(wid):
    geom = _run(["xdotool", "getwindowgeometry", "--shell", wid])
    width = height = 0
    for line in geom.splitlines():
        if line.startswith("WIDTH="):
            try:
                width = int(line.split("=", 1)[1])
            except ValueError:
                pass
        elif line.startswith("HEIGHT="):
            try:
                height = int(line.split("=", 1)[1])
            except ValueError:
                pass
    return width, height


def _close_extra_windows():
    if not _CLOSE_LOCK.acquire(False):
        return
    try:
        _close_extra_windows_locked()
    finally:
        _CLOSE_LOCK.release()


def _close_extra_windows_locked():
    pids = _sublime_pids()
    if not pids:
        return
    for pid in pids:
        out = _run(["xdotool", "search", "--pid", pid])
        if not out:
            continue
        for wid in out.split():
            title = _run(["xdotool", "getwindowname", wid]).strip()
            # Normal editor windows contain " - Sublime Text"; the license
            # reminder dialog has no title. Leave other dialogs (e.g. Save
            # File, Enter License) alone.
            if title:
                continue
            width, height = _window_size(wid)
            # Skip Sublime's tiny hidden helper windows.
            if width < MIN_WINDOW_SIZE or height < MIN_WINDOW_SIZE:
                continue
            # Dismiss with Escape on the focused dialog rather than closing
            # the window: xdotool windowclose (WM_DELETE) can terminate
            # Sublime Text, and GTK ignores synthetic --window key events here.
            _run(["xdotool", "windowfocus", wid])
            time.sleep(0.05)
            if _run(["xdotool", "getwindowfocus"]).strip() == wid:
                _run(["xdotool", "key", "--clearmodifiers", "Escape"])


def _poller():
    while True:
        try:
            _close_extra_windows()
        except Exception:
            pass
        time.sleep(POLL_INTERVAL)


def _burst_check():
    """Poll tightly right after a save to catch the popup immediately."""
    deadline = time.time() + BURST_DURATION
    while time.time() < deadline:
        try:
            _close_extra_windows()
        except Exception:
            pass
        time.sleep(BURST_INTERVAL)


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


def _start_burst():
    if getattr(_start_burst, "_active", False):
        return
    _start_burst._active = True

    def run():
        try:
            _burst_check()
        finally:
            _start_burst._active = False

    t = threading.Thread(target=run)
    t.daemon = True
    t.start()


class LicensePopupCleaner(sublime_plugin.EventListener):
    def on_post_save_async(self, view):
        _start_burst()

    def on_activated_async(self, view):
        _close_extra_windows()
