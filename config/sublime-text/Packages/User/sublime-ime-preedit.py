"""Render Japanese IME preedit text inline at the caret.

Sublime Text disables GTK's preedit popup, so while composing with IBus/Mozc
nothing is shown in the buffer. The LD_PRELOAD helper (sublime-ime.so) writes
the current preedit string to a file; this plugin polls that file and shows it
as an inline phantom at the caret. Committed text is inserted by Sublime as
usual, and the phantom disappears when the preedit becomes empty.
"""

import html
import os

import sublime
import sublime_plugin

POLL_MS = 40
PHANTOM_KEY = "sublime_ime_preedit"


def _preedit_path():
    p = os.environ.get("SUBLIME_IME_PREEDIT_FILE")
    if p:
        return p
    runtime_dir = os.environ.get("XDG_RUNTIME_DIR")
    if runtime_dir:
        return os.path.join(runtime_dir, "sublime-ime.preedit")
    return "/tmp/sublime-ime-%d.preedit" % os.getuid()


def _read_preedit():
    try:
        with open(_preedit_path(), "r", encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return ""


def plugin_loaded():
    # Drop a stale preedit left behind by a previous instance.
    try:
        with open(_preedit_path(), "w", encoding="utf-8") as f:
            f.write("")
    except OSError:
        pass


class SublimeImePreedit(sublime_plugin.EventListener):
    def __init__(self):
        self._started = False
        self._text = None
        self._view = None

    def on_activated(self, view):
        self._ensure_started()

    def on_new(self, view):
        self._ensure_started()

    def on_modified(self, view):
        self._ensure_started()
        self._refresh()

    def _ensure_started(self):
        if not self._started:
            self._started = True
            sublime.set_timeout(self._tick, POLL_MS)

    def _clear(self, view):
        if view is None:
            return
        try:
            view.erase_phantoms(PHANTOM_KEY)
        except Exception:
            pass

    def _tick(self):
        try:
            self._refresh()
        except Exception:
            pass
        sublime.set_timeout(self._tick, POLL_MS)

    def _refresh(self):
        window = sublime.active_window()
        view = window.active_view() if window is not None else None
        if view is not None and view.settings().get("is_widget", False):
            view = None
        view_id = view.id() if view is not None else None
        if self._view is not None and view_id != self._view.id():
            self._clear(self._view)
            self._view = None
            self._text = None
        if view is None or view.is_read_only():
            return

        text = _read_preedit()
        if text == self._text and view_id == (self._view.id() if self._view else None):
            return
        self._view = view
        self._text = text

        if not text:
            self._clear(view)
            return

        point = view.sel()[0].b if len(view.sel()) > 0 else 0
        point = max(0, min(point, view.size()))
        region = sublime.Region(point, point)
        # Match the editor foreground so the preedit stays readable on any
        # color scheme (irrelevant/absent for the default theme).
        color = view.style_for_scope(view.scope_name(point)).get("foreground")
        style = ' style="color: %s"' % color if color else ""
        content = "<u%s>%s</u>" % (style, html.escape(text))
        try:
            view.add_phantom(PHANTOM_KEY, region, content, sublime.LAYOUT_INLINE)
        except Exception:
            pass
