# -*- coding: utf-8 -*-
"""Automatically dismiss Sublime Text's unregistered license popup.

Sublime Text 4 shows a titleless GTK modal dialog (WM_CLASS "sublime_text")
when saving in an unregistered install. This plugin watches Sublime's X11
top-level windows via libX11 (ctypes) and sends Escape through XTest as
soon as the dialog is mapped, so it is dismissed within milliseconds.

Sublime must run on X11/XWayland (GDK_BACKEND=x11), set up by
modules/core/sublimetext.sh.
"""

import ctypes
import threading
import time

import sublime
import sublime_plugin

POLL_INTERVAL = 0.01
MIN_WINDOW_SIZE = 50
SUBLIME_CLASS = "sublime_text"
ESCAPE_KEYSYM = 0xFF1B
REVERT_TO_PARENT = 2
CURRENT_TIME = 0


# ---------------------------------------------------------------------------
# X11 bindings (minimal subset via libX11 / libXtst)
# ---------------------------------------------------------------------------
class _XWindowAttributes(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_int),
        ("y", ctypes.c_int),
        ("width", ctypes.c_int),
        ("height", ctypes.c_int),
        ("border_width", ctypes.c_int),
        ("depth", ctypes.c_int),
        ("visual", ctypes.c_void_p),
        ("root", ctypes.c_ulong),
        ("c_class", ctypes.c_int),
        ("bit_gravity", ctypes.c_int),
        ("win_gravity", ctypes.c_int),
        ("backing_store", ctypes.c_int),
        ("backing_planes", ctypes.c_ulong),
        ("backing_pixel", ctypes.c_ulong),
        ("save_under", ctypes.c_int),
        ("colormap", ctypes.c_ulong),
        ("map_installed", ctypes.c_int),
        ("map_state", ctypes.c_int),
        ("all_event_masks", ctypes.c_long),
        ("your_event_mask", ctypes.c_long),
        ("do_not_propagate_mask", ctypes.c_long),
        ("override_redirect", ctypes.c_int),
        ("screen", ctypes.c_void_p),
    ]


class _XClassHint(ctypes.Structure):
    _fields_ = [("res_name", ctypes.c_void_p), ("res_class", ctypes.c_void_p)]


class _XClientMessageData(ctypes.Union):
    _fields_ = [
        ("b", ctypes.c_char * 20),
        ("s", ctypes.c_short * 10),
        ("l", ctypes.c_long * 5),
    ]


class _XClientMessageEvent(ctypes.Structure):
    _fields_ = [
        ("type", ctypes.c_int),
        ("serial", ctypes.c_ulong),
        ("send_event", ctypes.c_int),
        ("display", ctypes.c_void_p),
        ("window", ctypes.c_ulong),
        ("message_type", ctypes.c_ulong),
        ("format", ctypes.c_int),
        ("data", _XClientMessageData),
    ]


CLIENT_MESSAGE = 33


IS_VIEWABLE = 2  # IsViewable from X.h

# Xlib calls the process-wide error handler (and exits by default) when a
# window disappears between XQueryTree and a property query. Ignore those
# races so the watcher thread survives.
_XErrorHandler = ctypes.CFUNCTYPE(ctypes.c_int, ctypes.c_void_p, ctypes.c_void_p)


def _ignore_x_error(_display, _event):
    return 0


_IGNORE_X_ERROR = _XErrorHandler(_ignore_x_error)


class _X11(object):
    def __init__(self):
        self.xlib = None
        self.xtst = None
        self.display = None
        self.root = None
        self.net_wm_name = 0
        self.utf8_string = 0
        self.escape_keycode = 0
        self._load()

    def _load(self):
        try:
            xlib = ctypes.CDLL("libX11.so.6")
            xlib.XOpenDisplay.argtypes = [ctypes.c_char_p]
            xlib.XOpenDisplay.restype = ctypes.c_void_p
            xlib.XDefaultRootWindow.argtypes = [ctypes.c_void_p]
            xlib.XDefaultRootWindow.restype = ctypes.c_ulong
            xlib.XQueryTree.argtypes = [
                ctypes.c_void_p,
                ctypes.c_ulong,
                ctypes.POINTER(ctypes.c_ulong),
                ctypes.POINTER(ctypes.c_ulong),
                ctypes.POINTER(ctypes.POINTER(ctypes.c_ulong)),
                ctypes.POINTER(ctypes.c_uint),
            ]
            xlib.XQueryTree.restype = ctypes.c_int
            xlib.XGetWindowAttributes.argtypes = [
                ctypes.c_void_p,
                ctypes.c_ulong,
                ctypes.POINTER(_XWindowAttributes),
            ]
            xlib.XGetWindowAttributes.restype = ctypes.c_int
            xlib.XGetClassHint.argtypes = [
                ctypes.c_void_p,
                ctypes.c_ulong,
                ctypes.POINTER(_XClassHint),
            ]
            xlib.XGetClassHint.restype = ctypes.c_int
            xlib.XFetchName.argtypes = [
                ctypes.c_void_p,
                ctypes.c_ulong,
                ctypes.POINTER(ctypes.c_void_p),
            ]
            xlib.XFetchName.restype = ctypes.c_int
            xlib.XInternAtom.argtypes = [
                ctypes.c_void_p,
                ctypes.c_char_p,
                ctypes.c_int,
            ]
            xlib.XInternAtom.restype = ctypes.c_ulong
            xlib.XGetWindowProperty.argtypes = [
                ctypes.c_void_p,
                ctypes.c_ulong,
                ctypes.c_ulong,
                ctypes.c_long,
                ctypes.c_long,
                ctypes.c_int,
                ctypes.c_ulong,
                ctypes.POINTER(ctypes.c_ulong),
                ctypes.POINTER(ctypes.c_int),
                ctypes.POINTER(ctypes.c_ulong),
                ctypes.POINTER(ctypes.c_ulong),
                ctypes.POINTER(ctypes.c_void_p),
            ]
            xlib.XGetWindowProperty.restype = ctypes.c_int
            xlib.XFree.argtypes = [ctypes.c_void_p]
            xlib.XFree.restype = ctypes.c_int
            xlib.XFlush.argtypes = [ctypes.c_void_p]
            xlib.XFlush.restype = ctypes.c_int
            xlib.XUnmapWindow.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
            xlib.XUnmapWindow.restype = ctypes.c_int
            xlib.XKeysymToKeycode.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
            xlib.XKeysymToKeycode.restype = ctypes.c_ubyte
            xlib.XSetInputFocus.argtypes = [
                ctypes.c_void_p,
                ctypes.c_ulong,
                ctypes.c_int,
                ctypes.c_ulong,
            ]
            xlib.XSetInputFocus.restype = ctypes.c_int
            xlib.XGetInputFocus.argtypes = [
                ctypes.c_void_p,
                ctypes.POINTER(ctypes.c_ulong),
                ctypes.POINTER(ctypes.c_int),
            ]
            xlib.XGetInputFocus.restype = ctypes.c_int
            xlib.XSync.argtypes = [ctypes.c_void_p, ctypes.c_int]
            xlib.XSync.restype = ctypes.c_int
            xlib.XSendEvent.argtypes = [
                ctypes.c_void_p,
                ctypes.c_ulong,
                ctypes.c_int,
                ctypes.c_long,
                ctypes.c_void_p,
            ]
            xlib.XSendEvent.restype = ctypes.c_int
            xlib.XGetTransientForHint.argtypes = [
                ctypes.c_void_p,
                ctypes.c_ulong,
                ctypes.POINTER(ctypes.c_ulong),
            ]
            xlib.XGetTransientForHint.restype = ctypes.c_int
            xlib.XSetErrorHandler.argtypes = [_XErrorHandler]
            xlib.XSetErrorHandler.restype = ctypes.c_void_p
            xlib.XSetErrorHandler(_IGNORE_X_ERROR)
            self.xlib = xlib
        except Exception:
            self.xlib = None
            return

        try:
            xtst = ctypes.CDLL("libXtst.so.6")
            xtst.XTestFakeKeyEvent.argtypes = [
                ctypes.c_void_p,
                ctypes.c_uint,
                ctypes.c_int,
                ctypes.c_ulong,
            ]
            xtst.XTestFakeKeyEvent.restype = ctypes.c_int
            self.xtst = xtst
        except Exception:
            self.xtst = None

    def ensure_display(self):
        if self.xlib is None:
            return False
        if self.display:
            return True
        dpy = self.xlib.XOpenDisplay(None)
        if not dpy:
            return False
        self.display = dpy
        self.root = self.xlib.XDefaultRootWindow(dpy)
        self.net_wm_name = self.xlib.XInternAtom(dpy, b"_NET_WM_NAME", 0)
        self.utf8_string = self.xlib.XInternAtom(dpy, b"UTF8_STRING", 0)
        self.wm_protocols = self.xlib.XInternAtom(dpy, b"WM_PROTOCOLS", 0)
        self.wm_delete = self.xlib.XInternAtom(dpy, b"WM_DELETE_WINDOW", 0)
        self.escape_keycode = self.xlib.XKeysymToKeycode(dpy, ESCAPE_KEYSYM)
        return True

    def _is_sublime(self, wid):
        hint = _XClassHint()
        if not self.xlib.XGetClassHint(self.display, wid, ctypes.byref(hint)):
            return False
        matched = False
        for ptr in (hint.res_name, hint.res_class):
            if ptr:
                if ctypes.string_at(ptr).decode("utf-8", "replace").lower() == SUBLIME_CLASS:
                    matched = True
        # XGetClassHint allocates both strings; free them via XFree.
        if hint.res_name:
            self.xlib.XFree(hint.res_name)
        if hint.res_class:
            self.xlib.XFree(hint.res_class)
        return matched

    def _has_title(self, wid):
        name = ctypes.c_void_p()
        if self.xlib.XFetchName(self.display, wid, ctypes.byref(name)):
            has = bool(name.value and ctypes.string_at(name.value))
            if name.value:
                self.xlib.XFree(name.value)
            if has:
                return True
        # Many GTK/UTF-8 clients set only _NET_WM_NAME.
        actual_type = ctypes.c_ulong()
        actual_format = ctypes.c_int()
        nitems = ctypes.c_ulong()
        bytes_after = ctypes.c_ulong()
        prop = ctypes.c_void_p()
        status = self.xlib.XGetWindowProperty(
            self.display,
            wid,
            self.net_wm_name,
            0,
            1024,
            0,
            self.utf8_string,
            ctypes.byref(actual_type),
            ctypes.byref(actual_format),
            ctypes.byref(nitems),
            ctypes.byref(bytes_after),
            ctypes.byref(prop),
        )
        if status == 0 and prop.value:
            has = bool(nitems.value and ctypes.string_at(prop.value))
            self.xlib.XFree(prop.value)
            return has
        return False

    def find_dialogs(self):
        """Return X window ids of the license popup dialogs.

        The unregistered license popup is a titleless modal dialog with no
        WM_TRANSIENT_FOR parent. Sublime's own confirmation dialogs (Save
        changes?, etc.) also have no title, but they do set WM_TRANSIENT_FOR,
        so skip those.
        """
        found = []
        if not self.ensure_display():
            return found
        try:
            root_ret = ctypes.c_ulong()
            parent_ret = ctypes.c_ulong()
            children = ctypes.POINTER(ctypes.c_ulong)()
            nchildren = ctypes.c_uint()
            if not self.xlib.XQueryTree(
                self.display,
                self.root,
                ctypes.byref(root_ret),
                ctypes.byref(parent_ret),
                ctypes.byref(children),
                ctypes.byref(nchildren),
            ):
                return found
            try:
                for i in range(nchildren.value):
                    wid = children[i]
                    attrs = _XWindowAttributes()
                    if not self.xlib.XGetWindowAttributes(
                        self.display, wid, ctypes.byref(attrs)
                    ):
                        continue
                    if attrs.map_state != IS_VIEWABLE:
                        continue
                    if attrs.width < MIN_WINDOW_SIZE or attrs.height < MIN_WINDOW_SIZE:
                        continue
                    if not self._is_sublime(wid):
                        continue
                    if self._has_title(wid):
                        continue
                    if self._has_transient(wid):
                        continue
                    found.append(wid)
            finally:
                if children:
                    self.xlib.XFree(ctypes.cast(children, ctypes.c_void_p))
        except Exception:
            found = []
        return found

    def _has_transient(self, wid):
        parent = ctypes.c_ulong()
        return bool(
            self.xlib.XGetTransientForHint(self.display, wid, ctypes.byref(parent))
            and parent.value
        )

    def unmap_window(self, wid):
        """Hide the dialog immediately (before GTK paints it)."""
        self.xlib.XUnmapWindow(self.display, wid)
        self.xlib.XSync(self.display, 0)

    def send_delete(self, wid):
        """Ask the dialog to close via WM_DELETE_WINDOW (no focus needed)."""
        ev = _XClientMessageEvent()
        ev.type = CLIENT_MESSAGE
        ev.send_event = 1
        ev.display = self.display
        ev.window = wid
        ev.message_type = self.wm_protocols
        ev.format = 32
        ev.data.l[0] = self.wm_delete
        ev.data.l[1] = CURRENT_TIME
        self.xlib.XSendEvent(self.display, wid, 0, 0, ctypes.byref(ev))
        self.xlib.XSync(self.display, 0)

    def focus_window(self, wid):
        self.xlib.XSetInputFocus(self.display, wid, REVERT_TO_PARENT, CURRENT_TIME)
        self.xlib.XSync(self.display, 0)

    def send_escape(self):
        """Send an Escape key press/release via XTest (no subprocess)."""
        if self.xtst is None:
            return False
        if not self.escape_keycode:
            self.escape_keycode = self.xlib.XKeysymToKeycode(
                self.display, ESCAPE_KEYSYM
            )
        if not self.escape_keycode:
            return False
        self.xtst.XTestFakeKeyEvent(self.display, self.escape_keycode, 1, 0)
        self.xlib.XSync(self.display, 0)
        time.sleep(0.015)
        self.xtst.XTestFakeKeyEvent(self.display, self.escape_keycode, 0, 0)
        self.xlib.XSync(self.display, 0)
        return True


# ---------------------------------------------------------------------------
# Watcher thread
# ---------------------------------------------------------------------------
def _watcher_loop():
    x = _X11()
    while True:
        try:
            for wid in x.find_dialogs():
                # Hide it first so it never gets painted, then close it via
                # WM_DELETE_WINDOW. Focusing and sending Escape let the GTK
                # dialog flash briefly before closing.
                x.unmap_window(wid)
                x.send_delete(wid)
        except Exception:
            pass
        time.sleep(POLL_INTERVAL)


def _start_once():
    if getattr(_start_once, "_started", False):
        return
    _start_once._started = True
    t = threading.Thread(target=_watcher_loop)
    t.daemon = True
    t.start()


def plugin_loaded():
    _start_once()


if int(sublime.version()) < 3000:
    _start_once()


class LicensePopupCleaner(sublime_plugin.EventListener):
    pass
