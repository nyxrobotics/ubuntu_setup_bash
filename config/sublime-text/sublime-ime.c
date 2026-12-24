/*
 * LD_PRELOAD helper that exposes Sublime Text's GTK IM context preedit
 * string to a Sublime plugin (sublime-ime-preedit.py).
 *
 * Sublime Text resolves its GTK IME functions with dlsym(), and it calls
 * gtk_im_context_set_use_preedit(ctx, 0), so neither plain symbol
 * interposition nor the GTK preedit popup window works. We interpose
 * dlsym() to intercept the IME calls, force use_preedit on, watch the
 * context's "preedit-changed" signal and write the current preedit text
 * (UTF-8) to a file that the plugin displays inline at the caret.
 *
 * File path: $SUBLIME_IME_PREEDIT_FILE, else
 *            $XDG_RUNTIME_DIR/sublime-ime.preedit, else
 *            /tmp/sublime-ime-<uid>.preedit
 *
 * Build: gcc -shared -fPIC -O2 -o sublime-ime.so sublime-ime.c -ldl
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

typedef struct _GtkIMContext GtkIMContext;
typedef void (*GCallback)(void);
typedef void (*GClosureNotify)(void *data, void *closure);
typedef unsigned int GConnectFlags;

static void *(*real_dlsym)(void *, const char *) = NULL;
static void *g_gtk_handle = NULL;
static int (*real_filter)(GtkIMContext *, void *event) = NULL;
static void (*real_use_preedit)(GtkIMContext *, int use) = NULL;
static void (*real_client_window)(GtkIMContext *, void *win) = NULL;
static void (*real_focus_in)(GtkIMContext *) = NULL;
static void (*real_focus_out)(GtkIMContext *) = NULL;
static GtkIMContext *hooked_ctxs[16];
static int hooked_count = 0;

static void *lib_sym(const char *name) {
    if (!real_dlsym) real_dlsym = (void *(*)(void *, const char *))dlvsym(RTLD_NEXT, "dlsym", "GLIBC_2.2.5");
    if (!real_dlsym) return NULL;
    void *s = real_dlsym(RTLD_DEFAULT, name);
    if (!s && g_gtk_handle) s = real_dlsym(g_gtk_handle, name);
    if (!s) {
        static void *gtk = NULL;
        if (!gtk) gtk = dlopen("libgtk-3.so.0", RTLD_NOW | RTLD_GLOBAL);
        if (gtk) s = real_dlsym(gtk, name);
    }
    return s;
}

static const char *preedit_path(void) {
    static char path[512];
    if (path[0]) return path;
    const char *p = getenv("SUBLIME_IME_PREEDIT_FILE");
    if (p && *p) {
        snprintf(path, sizeof path, "%s", p);
        return path;
    }
    const char *rt = getenv("XDG_RUNTIME_DIR");
    if (rt && *rt) {
        snprintf(path, sizeof path, "%s/sublime-ime.preedit", rt);
        return path;
    }
    snprintf(path, sizeof path, "/tmp/sublime-ime-%d.preedit", (int)getuid());
    return path;
}

static void write_preedit(const char *s, int len) {
    char tmp[600];
    const char *path = preedit_path();
    static unsigned int seq = 0;
    snprintf(tmp, sizeof tmp, "%s.tmp.%d.%u", path, (int)getpid(), ++seq);
    int fd = open(tmp, O_WRONLY | O_CREAT | O_TRUNC, 0600);
    if (fd < 0) return;
    int off = 0;
    while (s && off < len) {
        ssize_t n = write(fd, s + off, (size_t)(len - off));
        if (n <= 0) break;
        off += (int)n;
    }
    close(fd);
    if (rename(tmp, path) != 0) unlink(tmp);
}

static char g_last_preedit[256];

static void refresh_preedit_clear(void) {
    if (g_last_preedit[0] == '\0') return;
    g_last_preedit[0] = '\0';
    write_preedit("", 0);
}

static void refresh_preedit(GtkIMContext *ctx) {
    typedef void (*GetPreeditFn)(GtkIMContext *, char **, void **, int *);
    static GetPreeditFn get_preedit = NULL;
    char *str = NULL;
    void *attrs = NULL;
    int cursor = 0;
    if (!get_preedit) get_preedit = (GetPreeditFn)lib_sym("gtk_im_context_get_preedit_string");
    if (get_preedit && ctx) {
        get_preedit(ctx, &str, &attrs, &cursor);
        /* Do not free attrs: some versions return a static/singleton. */
    }
    const char *cur = (str && strlen(str) < sizeof g_last_preedit) ? str : "";
    if (strcmp(g_last_preedit, cur) == 0) {
        if (str) free(str);
        return;
    }
    snprintf(g_last_preedit, sizeof g_last_preedit, "%s", cur);
    write_preedit(cur, (int)strlen(cur));
    if (str) free(str);
}

static void on_preedit_changed(GtkIMContext *ctx) {
    refresh_preedit(ctx);
}

static void on_commit(GtkIMContext *ctx, const char *str, void *data) {
    (void)ctx;
    (void)str;
    (void)data;
    /* Clear the preedit immediately on commit so no ghost text lingers. */
    refresh_preedit_clear();
}

static void hook_ctx(GtkIMContext *ctx) {
    if (!ctx) return;
    for (int i = 0; i < hooked_count; i++) {
        if (hooked_ctxs[i] == ctx) return;
    }
    if (hooked_count >= (int)(sizeof hooked_ctxs / sizeof hooked_ctxs[0])) return;
    hooked_ctxs[hooked_count++] = ctx;
    typedef unsigned long (*ConnFn)(void *, const char *, GCallback, void *, GClosureNotify, GConnectFlags);
    ConnFn conn = (ConnFn)lib_sym("g_signal_connect_data");
    if (!conn) return;
    conn(ctx, "preedit-changed", (GCallback)on_preedit_changed, NULL, NULL, 0);
    conn(ctx, "commit", (GCallback)on_commit, NULL, NULL, 0);
}

int gtk_im_context_filter_keypress_hook(GtkIMContext *ctx, void *event) {
    if (!real_filter) real_filter = (int (*)(GtkIMContext *, void *))lib_sym("gtk_im_context_filter_keypress");
    hook_ctx(ctx);
    int r = real_filter ? real_filter(ctx, event) : 0;
    /* Also refresh after the key: some engines only update on key events. */
    refresh_preedit(ctx);
    return r;
}

void gtk_im_context_set_use_preedit_hook(GtkIMContext *ctx, int use) {
    (void)use;
    if (!real_use_preedit) real_use_preedit = (void (*)(GtkIMContext *, int))lib_sym("gtk_im_context_set_use_preedit");
    hook_ctx(ctx);
    /* Sublime disables preedit; force it on so GTK keeps the preedit string. */
    if (real_use_preedit) real_use_preedit(ctx, 1);
}

void gtk_im_context_set_client_window_hook(GtkIMContext *ctx, void *win) {
    if (!real_client_window) real_client_window = (void (*)(GtkIMContext *, void *))lib_sym("gtk_im_context_set_client_window");
    hook_ctx(ctx);
    if (real_client_window) real_client_window(ctx, win);
}

void gtk_im_context_focus_in_hook(GtkIMContext *ctx) {
    if (!real_focus_in) real_focus_in = (void (*)(GtkIMContext *))lib_sym("gtk_im_context_focus_in");
    hook_ctx(ctx);
    if (real_focus_in) real_focus_in(ctx);
}

void gtk_im_context_focus_out_hook(GtkIMContext *ctx) {
    if (!real_focus_out) real_focus_out = (void (*)(GtkIMContext *))lib_sym("gtk_im_context_focus_out");
    if (real_focus_out) real_focus_out(ctx);
    refresh_preedit_clear();
}

void *dlsym(void *handle, const char *name) {
    if (!real_dlsym) real_dlsym = (void *(*)(void *, const char *))dlvsym(RTLD_NEXT, "dlsym", "GLIBC_2.2.5");
    void *sym = real_dlsym(handle, name);
    if (!sym) return sym;

    if (strncmp(name, "gtk_im_context_", 15) != 0) return sym;
    if (!g_gtk_handle) g_gtk_handle = handle;

    if (strcmp(name, "gtk_im_context_filter_keypress") == 0) {
        if (!real_filter) real_filter = (int (*)(GtkIMContext *, void *))sym;
        return (void *)gtk_im_context_filter_keypress_hook;
    }
    if (strcmp(name, "gtk_im_context_set_use_preedit") == 0) {
        if (!real_use_preedit) real_use_preedit = (void (*)(GtkIMContext *, int))sym;
        return (void *)gtk_im_context_set_use_preedit_hook;
    }
    if (strcmp(name, "gtk_im_context_set_client_window") == 0) {
        if (!real_client_window) real_client_window = (void (*)(GtkIMContext *, void *))sym;
        return (void *)gtk_im_context_set_client_window_hook;
    }
    if (strcmp(name, "gtk_im_context_focus_in") == 0) {
        if (!real_focus_in) real_focus_in = (void (*)(GtkIMContext *))sym;
        return (void *)gtk_im_context_focus_in_hook;
    }
    if (strcmp(name, "gtk_im_context_focus_out") == 0) {
        if (!real_focus_out) real_focus_out = (void (*)(GtkIMContext *))sym;
        return (void *)gtk_im_context_focus_out_hook;
    }
    return sym;
}
