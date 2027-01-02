#!/usr/bin/env python3
"""
WeChat-Keyboard-inspired Single-Canvas Cairo Touch Pinyin Keyboard
for Meizu 16s Pro (m1973) — "玄墨 · 石墨" OLED Design System.

Why single Gtk.DrawingArea + Cairo (zero Gtk.Button / zero Gtk.GestureDrag):
  - Mathematically impossible to leave stuck GTK/X11 CAPTURE pointer grabs
  - Zero separate POPUP windows (no X11 focus/grab interference)
  - Zero widget-tree destruction on tap (<1 ms repaint, fixed 1080x720 geometry)
  - Clean swipe-up digits/symbols (Q..P / A..L / Z..M), long-press digits/symbols,
    hold-to-repeat BackSpace, horizontal candidate scrolling, expanded candidate grid
  - Offline Rime frequency-ranked Pinyin engine (414 syllables, 24,000 words)
  - Persistent `xdotool -` stdin pipe (<3 ms keystroke latency, zero zombies)
  - AT-SPI2 focus auto-show/auto-hide + clean auto-dismiss when hw_buttons sheet opens
  - Maintains /tmp/m1973_kbd_rect (cleaned up on hide/SIGTERM/exit) so gt9886_touch.py
    never fires 550ms BTN_RIGHT or pinch-zoom inside the active keyboard
"""
import atexit
import fcntl
import gzip
import json
import math
import os
import signal
import subprocess
import sys
import time

os.environ.setdefault("DISPLAY", ":0")
os.environ.setdefault("HOME", "/root")
os.environ.setdefault("XDG_RUNTIME_DIR", "/tmp/runtime-root")

import cairo
import gi
gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("Pango", "1.0")
gi.require_version("PangoCairo", "1.0")
from gi.repository import Gdk, GLib, Gtk, Pango, PangoCairo

DICT_PATH = "/usr/local/share/m1973_pinyin.json.gz"
if not os.path.exists(DICT_PATH):
    DICT_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "m1973_pinyin.json.gz")
KBD_RECT_FILE = "/tmp/m1973_kbd_rect"

# Palette ("玄墨 · 石墨")
BG_ROOT = (0.000, 0.000, 0.000)
BG_BAR = (0.020, 0.020, 0.024)
BORDER_TOP = (0.141, 0.141, 0.161)
BORDER_HAIR = (0.106, 0.106, 0.122)

KEY_BG = (0.102, 0.102, 0.118)
KEY_BORDER = (0.145, 0.145, 0.169)
KEY_PRESS = (0.220, 0.220, 0.255)
KEY_FN = (0.067, 0.067, 0.078)
KEY_FN_BORDER = (0.122, 0.122, 0.141)
KEY_ACTIVE = (0.925, 0.922, 0.902)
KEY_ENTER = (0.784, 0.294, 0.192)
KEY_ENTER_PRESS = (0.878, 0.353, 0.243)

INK = (0.925, 0.922, 0.902)
INK_DARK = (0.043, 0.043, 0.047)
INK_MUTED = (0.690, 0.686, 0.667)
INK_SUB = (0.518, 0.514, 0.494)
INK_WHITE = (1.0, 1.0, 1.0)
ACCENT = (0.784, 0.294, 0.192)

ROW1 = [("q", "1"), ("w", "2"), ("e", "3"), ("r", "4"), ("t", "5"),
        ("y", "6"), ("u", "7"), ("i", "8"), ("o", "9"), ("p", "0")]
ROW2 = [("a", "@"), ("s", "#"), ("d", "$"), ("f", "%"), ("g", "&"),
        ("h", "-"), ("j", "/"), ("k", "("), ("l", ")")]
ROW3 = [("z", "*"), ("x", "\""), ("c", "'"), ("v", ":"), ("b", ";"), ("n", "!"), ("m", "?")]

# Exact X11 keysyms for every printable ASCII char (avoids xdotool `type` bugs on #, ', \, space, fast multi-touch!)
ASCII_KEYSYMS = {
    " ": "space", "\t": "Tab", "\n": "Return",
    "!": "exclam", "\"": "quotedbl", "#": "numbersign", "$": "dollar",
    "%": "percent", "&": "ampersand", "'": "apostrophe", "(": "parenleft",
    ")": "parenright", "*": "asterisk", "+": "plus", ",": "comma",
    "-": "minus", ".": "period", "/": "slash", ":": "colon",
    ";": "semicolon", "<": "less", "=": "equal", ">": "greater",
    "?": "question", "@": "at", "[": "bracketleft", "\\": "backslash",
    "]": "bracketright", "^": "asciicircum", "_": "underscore", "`": "grave",
    "{": "braceleft", "|": "bar", "}": "braceright", "~": "asciitilde",
}


def char_to_keysym(ch):
    if ch in ASCII_KEYSYMS:
        return ASCII_KEYSYMS[ch]
    o = ord(ch)
    if (48 <= o <= 57) or (65 <= o <= 90) or (97 <= o <= 122):
        return ch
    return f"U{o:04x}"

NUM_ROWS = [
    ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
    ["-", "/", ":", ";", "(", ")", "¥", "&", "@", "\""],
    ["符号", ".", ",", "?", "!", "'", "_", "=", "⌫"],
]
SYM_ROWS = [
    ["[", "]", "{", "}", "#", "%", "^", "*", "+", "="],
    ["\\", "|", "~", "<", ">", "$", "`", "·", "、", "："],
    ["123", "，", "。", "？", "！", "“", "”", "；", "⌫"],
]


def rounded_rect(cr, x, y, w, h, r):
    r = max(0.0, min(r, w * 0.5, h * 0.5))
    cr.new_sub_path()
    cr.arc(x + w - r, y + r, r, -math.pi / 2, 0)
    cr.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
    cr.arc(x + r, y + h - r, r, math.pi / 2, math.pi)
    cr.arc(x + r, y + r, r, math.pi, 3 * math.pi / 2)
    cr.close_path()


class PinyinEngine:
    def __init__(self, path):
        self.chars = {}
        self.words = {}
        self.prefix_keys = {}
        try:
            with gzip.open(path, "rt", encoding="utf-8") as f:
                data = json.load(f)
            self.chars = data.get("c", {})
            self.words = data.get("w", {})
            for k, vals in self.words.items():
                plen = min(len(k), 4)
                for n in range(2, plen + 1):
                    p = k[:n]
                    lst = self.prefix_keys.get(p)
                    if lst is None:
                        self.prefix_keys[p] = [(k, vals)]
                    elif len(lst) < 24:
                        lst.append((k, vals))
        except Exception as e:
            print(f"[kbd] dict warn: {e}", flush=True)

    def segment(self, py):
        out = []
        i = 0
        n = len(py)
        while i < n:
            matched = None
            for L in range(min(6, n - i), 0, -1):
                seg = py[i:i + L]
                if seg in self.chars:
                    matched = seg
                    break
            if matched:
                out.append(matched)
                i += len(matched)
            else:
                out.append(py[i])
                i += 1
        return out

    def query(self, py, limit=36):
        py = py.lower()
        if not py:
            return []
        res = []
        seen = set()

        def add(txt, clen):
            if txt and txt not in seen:
                seen.add(txt)
                res.append((txt, clen))

        for w in self.words.get(py, ()):
            add(w, len(py))
        for ch in self.chars.get(py, "")[:12]:
            add(ch, len(py))
        for L in range(len(py) - 1, 1, -1):
            for w in self.words.get(py[:L], ()):
                add(w, L)
            if len(res) >= limit:
                return res[:limit]
        if len(py) >= 2:
            for k, vals in self.prefix_keys.get(py[:min(len(py), 4)], ()):
                if k.startswith(py) and k != py:
                    for w in vals[:2]:
                        add(w, len(py))
                    if len(res) >= limit:
                        break
        segs = self.segment(py)
        if segs:
            s0 = segs[0]
            if len(s0) < len(py) and s0 in self.chars:
                for ch in self.chars[s0][:16]:
                    add(ch, len(s0))
            elif len(s0) == len(py):
                for ch in self.chars.get(s0, "")[12:]:
                    add(ch, len(s0))
        if not res:
            for syl, chars in self.chars.items():
                if syl.startswith(py):
                    for ch in chars[:4]:
                        add(ch, len(py))
                    if len(res) >= 16:
                        break
        return res[:limit]


class XdoPipe:
    """Single persistent `xdotool -` stdin pipe (<3 ms latency, zero zombies)."""
    def __init__(self):
        self.proc = None

    def _ensure(self):
        if self.proc is None or self.proc.poll() is not None:
            env = os.environ.copy()
            env.setdefault("DISPLAY", ":0")
            try:
                self.proc = subprocess.Popen(
                    ["xdotool", "-"],
                    stdin=subprocess.PIPE,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    env=env,
                    text=True,
                    bufsize=1,
                )
            except OSError:
                self.proc = None

    def send(self, line):
        self._ensure()
        if self.proc and self.proc.stdin:
            try:
                self.proc.stdin.write(line + "\n")
                self.proc.stdin.flush()
            except BrokenPipeError:
                self.proc = None
                self._ensure()
                if self.proc and self.proc.stdin:
                    try:
                        self.proc.stdin.write(line + "\n")
                        self.proc.stdin.flush()
                    except OSError:
                        pass

    def close(self):
        if self.proc is not None:
            try:
                self.proc.terminate()
            except OSError:
                pass
            self.proc = None


class CanvasKeyboard:
    def __init__(self):
        self.engine = PinyinEngine(DICT_PATH)
        self.xdo = XdoPipe()
        atexit.register(self._cleanup)

        self.zh_mode = ("--zh" in sys.argv)
        self.shifted = False
        self.caps_lock = False
        self.page = "alpha"   # alpha | num | sym
        self.ctrl_on = False
        self.alt_on = False
        self.buffer = ""
        self.cands = []
        self.expanded = False
        self.cand_scroll_x = 0.0
        self.cand_max_scroll = 0.0

        self.visible = True
        self.manual_hidden_for_obj = None
        self.auto_hide_timer = None
        self.last_focus_obj = None

        # Active touch state (pure coordinates, zero GTK grabs!)
        self.active_item = None       # dict hit item
        self.down_x = 0.0
        self.down_y = 0.0
        self.cur_x = 0.0
        self.cur_y = 0.0
        self.swipe_up = False
        self.longpress_fired = False
        self.longpress_id = None
        self.repeat_id = None
        self.cand_dragging = False
        self.cand_drag_start_x = 0.0
        self.cand_drag_moved = False
        self.last_shift_t = 0.0
        self._relayout_timer = None

        self.kw = 1080
        self.kh = 768
        self.bar_h = 124
        self.hit_items = []
        self.cand_items = []

        self.win = Gtk.Window(type=Gtk.WindowType.TOPLEVEL)
        self.win.set_title("m1973-keyboard")
        self.win.set_type_hint(Gdk.WindowTypeHint.DOCK)
        self.win.set_accept_focus(False)
        self.win.set_focus_on_map(False)
        self.win.set_keep_above(True)
        self.win.set_decorated(False)
        self.win.set_resizable(False)
        self.win.set_skip_taskbar_hint(True)
        self.win.set_skip_pager_hint(True)
        self.win.set_app_paintable(True)

        self.da = Gtk.DrawingArea()
        self.da.add_events(
            Gdk.EventMask.BUTTON_PRESS_MASK
            | Gdk.EventMask.BUTTON_RELEASE_MASK
            | Gdk.EventMask.BUTTON1_MOTION_MASK
            | Gdk.EventMask.POINTER_MOTION_MASK
            | Gdk.EventMask.LEAVE_NOTIFY_MASK
            | Gdk.EventMask.TOUCH_MASK
        )
        self.da.connect("draw", self._on_draw)
        self.da.connect("button-press-event", self._on_press)
        self.da.connect("motion-notify-event", self._on_motion)
        self.da.connect("button-release-event", self._on_release)
        self.da.connect("touch-event", self._on_touch)
        self.win.add(self.da)
        self.touch_seq_map = {}  # seq_key -> (item, down_x, down_y)
        self._last_touch_t = 0.0

        self._position_window()
        self._rebuild_layout()
        self.win.show_all()

        GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGUSR1, self._on_toggle_sig)
        GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGUSR2, self._on_relayout_sig)
        GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGTERM, self._on_term)

        scr = Gdk.Screen.get_default()
        if scr is not None:
            scr.connect("size-changed", self._on_screen_size_changed)

        if "--hidden" in sys.argv:
            self.hide_kbd(manual=False)

        GLib.idle_add(self._init_atspi)

    def _cleanup(self):
        if self._relayout_timer is not None:
            GLib.source_remove(self._relayout_timer)
            self._relayout_timer = None
        self._write_rect_file(False)
        self.xdo.close()

    def _on_term(self, *_):
        self._cleanup()
        Gtk.main_quit()
        return False

    def _write_rect_file(self, active):
        try:
            if active and hasattr(self, "_geom"):
                with open(KBD_RECT_FILE, "w") as f:
                    f.write("%d %d %d %d\n" % self._geom)
            elif os.path.exists(KBD_RECT_FILE):
                os.unlink(KBD_RECT_FILE)
        except OSError:
            pass

    def _position_window(self):
        scr = Gdk.Screen.get_default()
        sw = scr.get_width() if scr else 1080
        sh = scr.get_height() if scr else 2232
        if sw <= sh:
            kw, kh = sw, 768
            kx, ky = 0, sh - 128 - kh
            self.bar_h = 124
        else:
            kw, kh = min(sw - 120, 1460), 520
            kx, ky = (sw - kw) // 2, sh - 128 - kh
            self.bar_h = 92
        self.kw, self.kh = kw, kh
        self.win.set_default_size(kw, kh)
        self.win.set_size_request(kw, kh)
        self.win.move(kx, ky)
        self.win.resize(kw, kh)
        self._geom = (kx, ky, kx + kw, ky + kh)
        self._write_rect_file(self.visible)

    def _on_screen_size_changed(self, *_):
        if self._relayout_timer is not None:
            GLib.source_remove(self._relayout_timer)
        self._relayout_timer = GLib.timeout_add(150, self._do_debounced_relayout)

    def _do_debounced_relayout(self):
        self._relayout_timer = None
        self._position_window()
        self._rebuild_layout()
        self.da.queue_draw()
        return False

    def _on_relayout_sig(self, *_):
        if self._relayout_timer is not None:
            GLib.source_remove(self._relayout_timer)
            self._relayout_timer = None
        self._position_window()
        self._rebuild_layout()
        self.da.queue_draw()
        return True

    def _on_toggle_sig(self, *_):
        if self.visible:
            self.hide_kbd(manual=True)
        else:
            self.manual_hidden_for_obj = None
            self.show_kbd()
        return True

    def hide_kbd(self, manual=True):
        self._cancel_timers()
        self.active_item = None
        self.touch_seq_map.clear()
        if manual and self.last_focus_obj is not None:
            self.manual_hidden_for_obj = self.last_focus_obj
        self.visible = False
        self._write_rect_file(False)
        self.buffer = ""
        self.cands = []
        self.expanded = False
        self.cand_scroll_x = 0.0
        self.win.hide()

    def show_kbd(self):
        self.visible = True
        self._position_window()
        self._rebuild_layout()
        self.win.show_all()
        self._write_rect_file(True)
        self.da.queue_draw()

    def _cancel_timers(self):
        if self.longpress_id is not None:
            GLib.source_remove(self.longpress_id)
            self.longpress_id = None
        if self.repeat_id is not None:
            GLib.source_remove(self.repeat_id)
            self.repeat_id = None

    def _send_key(self, keysym):
        mods = []
        if self.ctrl_on:
            mods.append("ctrl")
        if self.alt_on:
            mods.append("alt")
        combo = "+".join(mods + [keysym]) if mods else keysym
        # CRITICAL: NEVER pass --clearmodifiers while a finger is touching the screen!
        # xdotool --clearmodifiers sees Button1Mask from the touch and synthesizes fake
        # XTEST ButtonPress events right back onto our keyboard window (multi-delete & freeze loop).
        self.xdo.send(f"key --delay 0 {combo}")
        if mods:
            self.ctrl_on = False
            self.alt_on = False
            self._rebuild_layout()
            self.da.queue_draw()

    def _send_text(self, text):
        if not text:
            return
        if (self.ctrl_on or self.alt_on) and len(text) == 1:
            self._send_key(char_to_keysym(text.lower()))
            return
        if len(text) == 1:
            sym = char_to_keysym(text)
            self.xdo.send(f"key --delay 0 {sym}")
        elif any(ord(c) > 127 for c in text):
            # Pure ASCII Unicode keysyms with 32ms spacing so X11/VTE never drops
            # the 2nd+ CJK char when xdotool reuses its temporary keysym slot!
            syms = " ".join(char_to_keysym(c) for c in text)
            self.xdo.send(f"key --delay 32 {syms}")
        else:
            syms = " ".join(char_to_keysym(c) for c in text)
            self.xdo.send(f"key --delay 12 {syms}")

    # ---- Layout Computation (fixed pixel geometry, never jumps!) ----
    def _rebuild_layout(self):
        self.hit_items = []
        W, H, bh = self.kw, self.kh, self.bar_h
        pad_x = 10
        gap = 7

        # Top Bar items
        if self.buffer and self.zh_mode:
            # Right-side action buttons inside candidate bar
            bw = 74
            self.hit_items.append({"kind": "bar", "act": "clear", "label": "✕",
                                   "x": W - pad_x - bw, "y": 14, "w": bw, "h": bh - 28})
            self.hit_items.append({"kind": "bar", "act": "expand", "label": "▴" if self.expanded else "▾",
                                   "x": W - pad_x - bw * 2 - 8, "y": 14, "w": bw, "h": bh - 28})
        else:
            actions = [
                ("Ctrl", "ctrl", self.ctrl_on),
                ("Alt", "alt", self.alt_on),
                ("Tab", "key:Tab", False),
                ("Esc", "key:Escape", False),
                ("←", "key:Left", False),
                ("↑", "key:Up", False),
                ("↓", "key:Down", False),
                ("→", "key:Right", False),
                ("收起", "hide", False),
            ]
            aw = (W - pad_x * 2 - gap * (len(actions) - 1)) / len(actions)
            ax = float(pad_x)
            for lbl, act, on in actions:
                self.hit_items.append({"kind": "bar", "act": act, "label": lbl, "on": on,
                                       "x": ax, "y": 16, "w": aw, "h": bh - 32})
                ax += aw + gap

        body_y = bh + 12
        body_h = H - body_y - 14
        row_gap = 10

        # Expanded candidate grid fills body cleanly (fixed height!)
        if self.expanded and self.cands:
            cols = 6
            rows_n = max(1, min(4, math.ceil(len(self.cands) / cols)))
            cw = (W - pad_x * 2 - gap * (cols - 1)) / cols
            ch = (body_h - row_gap * (rows_n - 1)) / rows_n
            for i, (txt, clen) in enumerate(self.cands[:cols * 4]):
                r, c = divmod(i, cols)
                self.hit_items.append({
                    "kind": "cand_grid", "text": txt, "clen": clen, "label": txt,
                    "x": pad_x + c * (cw + gap), "y": body_y + r * (ch + row_gap),
                    "w": cw, "h": ch,
                })
            return

        # 4 rows of keys
        rh = (body_h - row_gap * 3) / 4.0
        ys = [body_y + i * (rh + row_gap) for i in range(4)]

        if self.page == "alpha":
            # Row 1: Q..P (10 keys)
            kw1 = (W - pad_x * 2 - gap * 9) / 10.0
            for i, (ch, sub) in enumerate(ROW1):
                disp = ch.upper() if (self.zh_mode or self.shifted or self.caps_lock) else ch
                self.hit_items.append({"kind": "alpha", "ch": ch, "sub": sub, "label": disp,
                                       "x": pad_x + i * (kw1 + gap), "y": ys[0], "w": kw1, "h": rh})
            # Row 2: A..L (9 keys centered with side inset)
            inset = 40.0
            kw2 = (W - pad_x * 2 - inset * 2 - gap * 8) / 9.0
            for i, (ch, sub) in enumerate(ROW2):
                disp = ch.upper() if (self.zh_mode or self.shifted or self.caps_lock) else ch
                self.hit_items.append({"kind": "alpha", "ch": ch, "sub": sub, "label": disp,
                                       "x": pad_x + inset + i * (kw2 + gap), "y": ys[1], "w": kw2, "h": rh})
            # Row 3: Shift + Z..M + BackSpace
            fn_w = 132.0
            mid_w = W - pad_x * 2 - fn_w * 2 - gap * 8
            kw3 = mid_w / 7.0
            self.hit_items.append({"kind": "fn", "act": "shift",
                                   "label": "⇪" if self.caps_lock else "⇧",
                                   "on": self.shifted or self.caps_lock,
                                   "x": pad_x, "y": ys[2], "w": fn_w, "h": rh})
            cx = pad_x + fn_w + gap
            for ch, sub in ROW3:
                disp = ch.upper() if (self.zh_mode or self.shifted or self.caps_lock) else ch
                self.hit_items.append({"kind": "alpha", "ch": ch, "sub": sub, "label": disp,
                                       "x": cx, "y": ys[2], "w": kw3, "h": rh})
                cx += kw3 + gap
            self.hit_items.append({"kind": "bs", "act": "bs", "label": "⌫",
                                   "x": W - pad_x - fn_w, "y": ys[2], "w": fn_w, "h": rh})

            # Row 4: 123 | , | 中/EN | Space | . | Enter
            w_num, w_cm, w_lg, w_dt, w_ent = 122.0, 88.0, 92.0, 88.0, 156.0
            w_sp = W - pad_x * 2 - (w_num + w_cm + w_lg + w_dt + w_ent) - gap * 5
            x4 = float(pad_x)
            comma = "，" if self.zh_mode else ","
            dot = "。" if self.zh_mode else "."
            specs = [
                ("fn", "page:num", "123", w_num, False),
                ("text", comma, comma, w_cm, False),
                ("fn", "lang", "中" if self.zh_mode else "EN", w_lg, True),
                ("space", "space", "拼 音" if self.zh_mode else "English", w_sp, False),
                ("text", dot, dot, w_dt, False),
                ("enter", "enter", "确认" if self.buffer else "回车", w_ent, False),
            ]
            for kind, val, lbl, ww, is_lang in specs:
                self.hit_items.append({"kind": kind, "act": val, "label": lbl,
                                       "x": x4, "y": ys[3], "w": ww, "h": rh,
                                       "sub": ("EN" if self.zh_mode else "中") if is_lang else None})
                x4 += ww + gap
        else:
            rows = NUM_ROWS if self.page == "num" else SYM_ROWS
            for r_idx, row in enumerate(rows):
                if r_idx < 2:
                    ww = (W - pad_x * 2 - gap * (len(row) - 1)) / len(row)
                    rx = float(pad_x)
                    for lbl in row:
                        self.hit_items.append({"kind": "text", "act": lbl, "label": lbl,
                                               "x": rx, "y": ys[r_idx], "w": ww, "h": rh})
                        rx += ww + gap
                else:
                    fn_w = 132.0
                    mid_n = len(row) - 2
                    ww = (W - pad_x * 2 - fn_w * 2 - gap * (len(row) - 1)) / mid_n
                    rx = float(pad_x)
                    for lbl in row:
                        if lbl == "⌫":
                            self.hit_items.append({"kind": "bs", "act": "bs", "label": lbl,
                                                   "x": rx, "y": ys[r_idx], "w": fn_w, "h": rh})
                            rx += fn_w + gap
                        elif lbl in ("符号", "123"):
                            tgt = "page:sym" if lbl == "符号" else "page:num"
                            self.hit_items.append({"kind": "fn", "act": tgt, "label": lbl,
                                                   "x": rx, "y": ys[r_idx], "w": fn_w, "h": rh})
                            rx += fn_w + gap
                        else:
                            self.hit_items.append({"kind": "text", "act": lbl, "label": lbl,
                                                   "x": rx, "y": ys[r_idx], "w": ww, "h": rh})
                            rx += ww + gap
            w_ret, w_ent = 160.0, 160.0
            w_sp = W - pad_x * 2 - w_ret - w_ent - gap * 2
            self.hit_items.append({"kind": "fn", "act": "page:alpha", "label": "返回",
                                   "x": pad_x, "y": ys[3], "w": w_ret, "h": rh})
            self.hit_items.append({"kind": "space", "act": "space", "label": "空格",
                                   "x": pad_x + w_ret + gap, "y": ys[3], "w": w_sp, "h": rh})
            self.hit_items.append({"kind": "enter", "act": "enter", "label": "回车",
                                   "x": W - pad_x - w_ent, "y": ys[3], "w": w_ent, "h": rh})

    # ---- Cairo Rendering ----
    def _draw_text(self, cr, text, x, y, w, h, family, size_px, bold, color, halign="center", valign="center"):
        layout = PangoCairo.create_layout(cr)
        fd = Pango.FontDescription()
        fd.set_family(family)
        fd.set_absolute_size(size_px * Pango.SCALE)
        fd.set_weight(Pango.Weight.BOLD if bold else Pango.Weight.NORMAL)
        layout.set_font_description(fd)
        layout.set_text(text, -1)
        tw, th = layout.get_pixel_size()
        if halign == "center":
            tx = x + (w - tw) / 2.0
        elif halign == "right":
            tx = x + w - tw
        else:
            tx = x
        if valign == "center":
            ty = y + (h - th) / 2.0
        elif valign == "top":
            ty = y
        else:
            ty = y + h - th
        cr.set_source_rgb(*color)
        cr.move_to(tx, ty)
        PangoCairo.show_layout(cr, layout)
        return tw

    def _on_draw(self, _w, cr):
        W, H, bh = self.kw, self.kh, self.bar_h
        cr.set_source_rgb(*BG_ROOT)
        cr.rectangle(0, 0, W, H)
        cr.fill()

        # Bar background + hairline borders
        cr.set_source_rgb(*BG_BAR)
        cr.rectangle(0, 0, W, bh)
        cr.fill()
        cr.set_source_rgb(*BORDER_TOP)
        cr.set_line_width(1.0)
        cr.move_to(0, 0.5); cr.line_to(W, 0.5); cr.stroke()
        cr.set_source_rgb(*BORDER_HAIR)
        cr.move_to(0, bh - 0.5); cr.line_to(W, bh - 0.5); cr.stroke()

        # Composing Pinyin candidate strip (scrollable inside fixed bar_h!)
        self.cand_items = []
        if self.buffer and self.zh_mode:
            segs = "'".join(self.engine.segment(self.buffer))
            self._draw_text(cr, segs, 18, 6, W - 200, 34, "DejaVu Sans Mono", 24, True, ACCENT, "left", "center")

            clip_w = W - 184
            cr.save()
            cr.rectangle(8, 42, clip_w, bh - 48)
            cr.clip()
            cx = 12.0 - self.cand_scroll_x
            for idx, (txt, clen) in enumerate(self.cands[:28]):
                layout = PangoCairo.create_layout(cr)
                fd = Pango.FontDescription()
                fd.set_family("Noto Sans CJK SC")
                fd.set_absolute_size(40 * Pango.SCALE)
                fd.set_weight(Pango.Weight.SEMIBOLD if idx == 0 else Pango.Weight.NORMAL)
                layout.set_font_description(fd)
                layout.set_text(txt, -1)
                tw, th = layout.get_pixel_size()
                cw = tw + 38.0
                if idx == 0:
                    cr.set_source_rgb(0.114, 0.114, 0.133)
                    rounded_rect(cr, cx, 44, cw, bh - 52, 12)
                    cr.fill()
                cr.set_source_rgb(*(INK_WHITE if idx == 0 else INK))
                cr.move_to(cx + 19.0, 44 + (bh - 52 - th) / 2.0)
                PangoCairo.show_layout(cr, layout)
                self.cand_items.append({"text": txt, "clen": clen, "x": cx, "y": 42, "w": cw, "h": bh - 46})
                cx += cw + 10.0
            total_w = cx + self.cand_scroll_x - 12.0
            self.cand_max_scroll = max(0.0, total_w - clip_w)
            cr.restore()

        # Draw all key / bar / grid items
        for it in self.hit_items:
            x, y, w, h = it["x"], it["y"], it["w"], it["h"]
            kind = it["kind"]
            pressed = (self.active_item is it)
            if kind == "enter":
                bg = KEY_ENTER_PRESS if pressed else KEY_ENTER
                bd = bg
                fg = INK_WHITE
                fs = 33
                bold = True
            elif kind == "bar":
                bg = KEY_ACTIVE if it.get("on") else (KEY_PRESS if pressed else (0.078, 0.078, 0.090))
                bd = KEY_ACTIVE if it.get("on") else (0.133, 0.133, 0.153)
                fg = INK_DARK if it.get("on") else (0.88, 0.87, 0.85)
                fs = 26
                bold = True
            elif kind in ("fn", "bs"):
                bg = KEY_ACTIVE if it.get("on") else (KEY_PRESS if pressed else KEY_FN)
                bd = KEY_ACTIVE if it.get("on") else KEY_FN_BORDER
                fg = INK_DARK if it.get("on") else (0.86, 0.85, 0.83)
                fs = 31
                bold = True
            elif kind == "space":
                bg = KEY_PRESS if pressed else KEY_BG
                bd = KEY_BORDER
                fg = INK_MUTED
                fs = 28
                bold = False
            elif kind == "cand_grid":
                bg = KEY_PRESS if pressed else (0.086, 0.086, 0.102)
                bd = KEY_FN_BORDER
                fg = INK
                fs = 36
                bold = False
            elif kind == "alpha":
                bg = KEY_PRESS if pressed else KEY_BG
                bd = (0.28, 0.28, 0.32) if pressed else KEY_BORDER
                fg = INK
                fs = 45
                bold = False
            else:
                bg = KEY_PRESS if pressed else KEY_BG
                bd = KEY_BORDER
                fg = INK
                fs = 38
                bold = False

            cr.set_source_rgb(*bg)
            rounded_rect(cr, x, y, w, h, 14)
            cr.fill_preserve()
            cr.set_source_rgb(*bd)
            cr.set_line_width(1.0)
            cr.stroke()

            self._draw_text(cr, it["label"], x, y, w, h, "Noto Sans CJK SC", fs, bold, fg)
            sub = it.get("sub")
            if sub:
                scol = ACCENT if (pressed and (self.swipe_up or self.longpress_fired)) else INK_SUB
                self._draw_text(cr, sub, x, y + 7, w - 11, 24, "DejaVu Sans", 19, True, scol, "right", "top")

        # Inline floating key preview pill (drawn inside canvas — zero extra X11 popup windows!)
        if self.active_item and self.active_item["kind"] in ("alpha", "text"):
            it = self.active_item
            txt = it["sub"] if (it.get("sub") and (self.swipe_up or self.longpress_fired)) else it["label"]
            pw, ph = 98.0, 94.0
            px = max(8.0, min(W - pw - 8.0, it["x"] + (it["w"] - pw) / 2.0))
            py = max(6.0, it["y"] - ph - 10.0)
            cr.set_source_rgb(0.18, 0.18, 0.21)
            rounded_rect(cr, px, py, pw, ph, 16)
            cr.fill_preserve()
            cr.set_source_rgb(*(ACCENT if (self.swipe_up or self.longpress_fired) else (0.30, 0.30, 0.35)))
            cr.set_line_width(1.5)
            cr.stroke()
            self._draw_text(cr, txt, px, py, pw, ph, "Noto Sans CJK SC", 50, True, INK_WHITE)

        return True

    # ---- Pure Hit-Test & Touch Handling (ZERO grabs, ZERO XTEST feedback, multi-touch safe!) ----
    def _is_synthetic_xtest(self, event):
        try:
            dev = event.get_source_device()
            if dev and "xtest" in (dev.get_name() or "").lower():
                return True
        except Exception:
            pass
        return False

    def _on_touch(self, _w, event):
        # Handle multi-touch directly & return True so X11 never leaves stuck
        # implicit pointer grabs or Button1Mask during fast 2/3-finger thumb typing!
        et = event.type
        now = time.monotonic()
        self._last_touch_t = now
        # Prune any stale touch sequence whose TOUCH_END was lost (e.g. window hide or multi-touch wrap)
        for k, ts in list(self.touch_seq_map.items()):
            if now - ts > 1.5:
                self.touch_seq_map.pop(k, None)
        raw_seq = event.get_event_sequence() if hasattr(event, "get_event_sequence") else getattr(event, "sequence", None)
        seq = raw_seq if raw_seq is not None else 0
        try:
            hash(seq)
        except TypeError:
            seq = id(raw_seq)
        x, y = float(event.x), float(event.y)

        if et == Gdk.EventType.TOUCH_BEGIN:
            if len(self.touch_seq_map) == 0:
                self.touch_seq_map[seq] = now
                self._press_at(x, y)
            else:
                # True multi-finger rollover: commit previous key immediately, then press new key!
                prev_seq = next(iter(self.touch_seq_map.keys()))
                self.touch_seq_map.pop(prev_seq, None)
                self._release_at(self.cur_x, self.cur_y)
                self.touch_seq_map[seq] = now
                self._press_at(x, y)
        elif et == Gdk.EventType.TOUCH_UPDATE:
            if seq in self.touch_seq_map:
                self.touch_seq_map[seq] = now
                self._motion_at(x, y)
        elif et in (Gdk.EventType.TOUCH_END, Gdk.EventType.TOUCH_CANCEL):
            if seq in self.touch_seq_map:
                self.touch_seq_map.pop(seq, None)
                if et == Gdk.EventType.TOUCH_END:
                    self._release_at(x, y)
                else:
                    self._cancel_timers()
                    self.active_item = None
                    self.cand_dragging = False
                    self.da.queue_draw()
            elif len(self.touch_seq_map) == 1:
                # Fallback if PyGObject recreated boxed sequence wrapper on release
                self.touch_seq_map.clear()
                if et == Gdk.EventType.TOUCH_END:
                    self._release_at(x, y)
                else:
                    self._cancel_timers()
                    self.active_item = None
                    self.cand_dragging = False
                    self.da.queue_draw()
        return True

    def _hit(self, x, y):
        for it in self.hit_items:
            if it["x"] <= x <= it["x"] + it["w"] and it["y"] <= y <= it["y"] + it["h"]:
                return it
        return None

    def _on_press(self, _w, event):
        # Ignore GTK synthesized 2BUTTON_PRESS / 3BUTTON_PRESS, XTEST echoes,
        # and pointer-emulated echoes when native touch already handled it.
        if event.button != 1 or event.type != Gdk.EventType.BUTTON_PRESS:
            return True
        if self._is_synthetic_xtest(event):
            return True
        if self.touch_seq_map or (time.monotonic() - self._last_touch_t) < 0.08:
            return True
        return self._press_at(event.x, event.y)

    def _press_at(self, x, y):
        self._cancel_timers()
        self.down_x, self.down_y = x, y
        self.cur_x, self.cur_y = x, y
        self.swipe_up = False
        self.longpress_fired = False
        self.cand_dragging = False
        self.cand_drag_moved = False

        # Candidate horizontal strip hit-test
        if self.buffer and self.zh_mode and 38 <= y <= self.bar_h and x < self.kw - 170:
            self.cand_dragging = True
            self.cand_drag_start_x = x
            self.cand_start_scroll = self.cand_scroll_x
            return True

        it = self._hit(x, y)
        self.active_item = it
        if it is None:
            return True

        if it["kind"] == "bs":
            self._do_backspace()
            self.repeat_id = GLib.timeout_add(480, self._start_bs_repeat)
        elif it["kind"] == "alpha" and it.get("sub"):
            sub = it["sub"]
            def _fire_lp():
                self.longpress_id = None
                if self.active_item is it and not self.swipe_up:
                    self.longpress_fired = True
                    self._emit_sub(sub)
                    self.da.queue_draw()
                return False
            self.longpress_id = GLib.timeout_add(400, _fire_lp)

        self.da.queue_draw()
        return True

    def _on_motion(self, _w, event):
        if self._is_synthetic_xtest(event):
            return True
        if self.touch_seq_map or (time.monotonic() - self._last_touch_t) < 0.08:
            return True
        return self._motion_at(event.x, event.y)

    def _motion_at(self, x, y):
        self.cur_x, self.cur_y = x, y
        if self.cand_dragging:
            dx = self.cand_drag_start_x - x
            if abs(dx) > 8.0:
                self.cand_drag_moved = True
            self.cand_scroll_x = max(0.0, min(self.cand_max_scroll, self.cand_start_scroll + dx))
            self.da.queue_draw()
            return True
        it = self.active_item
        if it and it["kind"] == "bs" and self.repeat_id is not None:
            if self._hit(x, y) is not it:
                self._cancel_timers()
            return True
        if it and it["kind"] == "alpha" and it.get("sub") and not self.longpress_fired:
            dy = self.down_y - y
            if dy >= 30.0 and not self.swipe_up:
                self.swipe_up = True
                if self.longpress_id is not None:
                    GLib.source_remove(self.longpress_id)
                    self.longpress_id = None
                self.da.queue_draw()
            elif dy < 16.0 and self.swipe_up:
                self.swipe_up = False
                self.da.queue_draw()
        return True

    def _on_release(self, _w, event):
        if self._is_synthetic_xtest(event):
            return True
        if self.touch_seq_map or (time.monotonic() - self._last_touch_t) < 0.08:
            return True
        return self._release_at(event.x, event.y)

    def _release_at(self, x, y):
        self._cancel_timers()

        if self.cand_dragging:
            self.cand_dragging = False
            if not self.cand_drag_moved:
                for c in self.cand_items:
                    if c["x"] <= x <= c["x"] + c["w"]:
                        self._commit_cand(c["text"], c["clen"])
                        break
            self.da.queue_draw()
            return True

        it = self.active_item
        self.active_item = None
        was_swipe = self.swipe_up
        was_lp = self.longpress_fired
        self.swipe_up = False
        self.longpress_fired = False
        if it is None:
            self.da.queue_draw()
            return True

        kind = it["kind"]
        if kind == "alpha":
            if was_lp:
                pass
            elif was_swipe and it.get("sub"):
                self._emit_sub(it["sub"])
            else:
                ch = it["ch"]
                if self.zh_mode and not self.ctrl_on and not self.alt_on and not self.shifted and not self.caps_lock:
                    self.buffer += ch.lower()
                    self.cands = self.engine.query(self.buffer)
                    self.cand_scroll_x = 0.0
                    self._rebuild_layout()
                else:
                    out = ch.upper() if (self.shifted or self.caps_lock) else ch.lower()
                    self._send_text(out)
                    if self.shifted and not self.caps_lock:
                        self.shifted = False
                        self._rebuild_layout()
        elif kind == "text":
            self._send_text(it["act"])
        elif kind == "space":
            if self.buffer and self.zh_mode and self.cands:
                self._commit_cand(*self.cands[0])
            else:
                self._send_text(" ")
        elif kind == "enter":
            if self.buffer:
                raw = self.buffer
                self.buffer = ""
                self.cands = []
                self.expanded = False
                self._rebuild_layout()
                self._send_text(raw)
            else:
                self._send_key("Return")
        elif kind == "cand_grid":
            self._commit_cand(it["text"], it["clen"])
        elif kind == "fn":
            act = it["act"]
            if act == "shift":
                now = time.monotonic()
                if now - self.last_shift_t < 0.35:
                    self.caps_lock = not self.caps_lock
                    self.shifted = self.caps_lock
                else:
                    if self.caps_lock:
                        self.caps_lock = False
                        self.shifted = False
                    else:
                        self.shifted = not self.shifted
                self.last_shift_t = now
                self._rebuild_layout()
            elif act == "lang":
                if self.buffer:
                    self._send_text(self.buffer)
                    self.buffer = ""
                    self.cands = []
                    self.expanded = False
                self.zh_mode = not self.zh_mode
                self.cand_scroll_x = 0.0
                self.shifted = False
                self.caps_lock = False
                self.page = "alpha"
                self._rebuild_layout()
            elif act.startswith("page:"):
                if self.buffer:
                    self._send_text(self.buffer)
                    self.buffer = ""
                    self.cands = []
                    self.expanded = False
                self.page = act[5:]
                self._rebuild_layout()
        elif kind == "bar":
            act = it["act"]
            if act == "ctrl":
                self.ctrl_on = not self.ctrl_on
                self._rebuild_layout()
            elif act == "alt":
                self.alt_on = not self.alt_on
                self._rebuild_layout()
            elif act == "hide":
                self.hide_kbd(manual=True)
                return True
            elif act == "clear":
                self.buffer = ""
                self.cands = []
                self.expanded = False
                self.cand_scroll_x = 0.0
                self._rebuild_layout()
            elif act == "expand":
                self.expanded = not self.expanded
                self._rebuild_layout()
            elif act.startswith("key:"):
                self._send_key(act[4:])

        self.da.queue_draw()
        return True

    def _emit_sub(self, sub):
        if self.buffer:
            self._send_text(self.buffer)
            self.buffer = ""
            self.cands = []
            self.expanded = False
            self._rebuild_layout()
        self._send_text(sub)

    def _commit_cand(self, text, clen):
        self._send_text(text)
        self.buffer = self.buffer[clen:]
        self.expanded = False
        self.cand_scroll_x = 0.0
        self.cands = self.engine.query(self.buffer) if self.buffer else []
        self._rebuild_layout()
        self.da.queue_draw()

    def _start_bs_repeat(self):
        self.repeat_id = GLib.timeout_add(95, self._do_bs_repeat)
        return False

    def _do_bs_repeat(self):
        self._do_backspace()
        return True

    def _do_backspace(self):
        if self.buffer:
            self.buffer = self.buffer[:-1]
            self.cands = self.engine.query(self.buffer) if self.buffer else []
            self.cand_scroll_x = 0.0
            if not self.buffer:
                self.expanded = False
            self._rebuild_layout()
            self.da.queue_draw()
        else:
            self._send_key("BackSpace")

    # ---- AT-SPI2 Focus Auto-Show / Auto-Hide ----
    def _init_atspi(self):
        try:
            gi.require_version("Atspi", "2.0")
            from gi.repository import Atspi
            if Atspi.init() != 0:
                return False

            # Only true editable input widgets auto-pop the keyboard on bare focus.
            # Terminals intentionally stay clear on launch/window-switch; gt9886_touch.py
            # opens the keyboard only when the user taps inside the terminal text area.
            editable_roles = {
                Atspi.Role.ENTRY, Atspi.Role.PASSWORD_TEXT,
                Atspi.Role.TEXT, Atspi.Role.DOCUMENT_TEXT, Atspi.Role.PARAGRAPH,
            }
            always_editable = {Atspi.Role.PASSWORD_TEXT}

            def is_editable(acc):
                if acc is None:
                    return False
                try:
                    app = acc.get_application()
                    aname = (app.get_name() or "").lower() if app else ""
                    if "m1973-keyboard" in aname or "m1973_kbd" in aname:
                        return None
                    if "hw_buttons" in aname:
                        return "power_sheet"
                    role = acc.get_role()
                    if role not in editable_roles:
                        return False
                    if role in always_editable:
                        return True
                    return acc.get_state_set().contains(Atspi.StateType.EDITABLE)
                except Exception:
                    return False

            def cancel_hide():
                if self.auto_hide_timer is not None:
                    GLib.source_remove(self.auto_hide_timer)
                    self.auto_hide_timer = None

            def schedule_hide(delay=280):
                cancel_hide()
                def _go():
                    self.auto_hide_timer = None
                    if self.visible and not self.buffer:
                        self.hide_kbd(manual=False)
                    return False
                self.auto_hide_timer = GLib.timeout_add(delay, _go)

            def on_focus(event):
                try:
                    src = event.source
                    focused = (event.detail1 == 1) if "state-changed" in event.type else True
                    res = is_editable(src)
                    if res is None:
                        return
                    if res == "power_sheet" and focused:
                        # Always step aside cleanly when the hardware power sheet opens!
                        cancel_hide()
                        if self.visible:
                            GLib.idle_add(lambda: (self.hide_kbd(manual=False), False)[1])
                        return
                    if focused:
                        if res:
                            cancel_hide()
                            app_n = src.get_application().get_name() if src.get_application() else ""
                            key = (app_n, src.get_name() or "", src.get_role())
                            self.last_focus_obj = key
                            if self.manual_hidden_for_obj == key:
                                return
                            if not self.visible:
                                GLib.idle_add(self.show_kbd)
                        else:
                            self.manual_hidden_for_obj = None
                            schedule_hide()
                    else:
                        if res:
                            self.manual_hidden_for_obj = None
                            schedule_hide()
                except Exception:
                    pass

            self._atspi_listener = Atspi.EventListener.new(on_focus)
            self._atspi_listener.register("object:state-changed:focused")
            self._atspi_listener.register("focus:")
            print("[kbd] Cairo keyboard + AT-SPI2 auto-show ready", flush=True)
        except Exception as e:
            print(f"[kbd] AT-SPI2 warn: {e}", flush=True)
        return False


def main():
    # Single-instance flock guard so two keyboards can never stack on top of each other
    lock_fd = open("/tmp/m1973_kbd.lock", "w")
    try:
        fcntl.flock(lock_fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        print("[kbd] already running, skipping duplicate", flush=True)
        return
    lock_fd.write(str(os.getpid()))
    lock_fd.flush()
    CanvasKeyboard()
    Gtk.main()


if __name__ == "__main__":
    main()
