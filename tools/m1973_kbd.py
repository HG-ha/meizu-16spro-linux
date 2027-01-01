#!/usr/bin/env python3
"""
WeChat-Keyboard-inspired OLED Touch Pinyin Keyboard for Meizu 16s Pro (m1973)
Design system: "玄墨 · 石墨" — Pure #000000 canvas, #18181B rounded keycaps,
#ECEBE6 warm off-white ink, single Leica vermilion (#C84B31) Enter key.

Features:
  - Offline Rime frequency-ranked Pinyin engine (414 syllables + 24,000 words, 239 KB gz)
  - Multi-syllable segmentation & partial-word prefix commit (WeChat-style)
  - Floating key-preview bubble above your thumb
  - Long-press top row (Q..P) -> direct digits 1..0
  - Press-and-hold BackSpace auto-repeat
  - Linux quick-action bar when idle (Ctrl / Alt / Tab / Esc / Arrow keys / Hide)
  - Full 123 / Symbol layout + English/Chinese instant switch
  - Zero focus stealing (set_accept_focus(False), WindowTypeHint.DOCK)
  - Instant <5ms show/hide via SIGUSR1 from toggle_osk.sh
"""
import gzip
import json
import os
import signal
import subprocess
import sys

os.environ.setdefault("DISPLAY", ":0")
os.environ.setdefault("HOME", "/root")
os.environ.setdefault("XDG_RUNTIME_DIR", "/tmp/runtime-root")

import gi
gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, GLib, Gtk

DICT_PATH = "/usr/local/share/m1973_pinyin.json.gz"
if not os.path.exists(DICT_PATH):
    DICT_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "m1973_pinyin.json.gz")
KBD_RECT_FILE = "/tmp/m1973_kbd_rect"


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
            # Build fast 1..4-char prefix bucket index for snappy typing suggestions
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
            print(f"[kbd] dict load warn: {e}", flush=True)

    def segment(self, py):
        """Greedy longest-match syllable segmentation for display (e.g. nihao -> ['ni','hao'])."""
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
        """Returns list of (display_text, consume_len)."""
        py = py.lower()
        if not py:
            return []
        res = []
        seen = set()

        def add(txt, clen):
            if txt and txt not in seen:
                seen.add(txt)
                res.append((txt, clen))

        # 1. Exact multi-character word match
        for w in self.words.get(py, ()):
            add(w, len(py))

        # 2. Exact single-character match
        cs = self.chars.get(py, "")
        for ch in cs[:12]:
            add(ch, len(py))

        # 3. Longest prefix word match (e.g. 'womenh' -> '我们')
        for L in range(len(py) - 1, 1, -1):
            pref = py[:L]
            for w in self.words.get(pref, ()):
                add(w, L)
            if len(res) >= limit:
                return res[:limit]

        # 4. Forward completion suggestions (e.g. 'shuruf' -> '输入法')
        if len(py) >= 2:
            bucket = self.prefix_keys.get(py[:min(len(py), 4)], ())
            for k, vals in bucket:
                if k.startswith(py) and k != py:
                    for w in vals[:2]:
                        add(w, len(py))
                    if len(res) >= limit:
                        break

        # 5. First syllable single characters (allows composing word-by-word)
        segs = self.segment(py)
        if segs:
            s0 = segs[0]
            if len(s0) < len(py) and s0 in self.chars:
                for ch in self.chars[s0][:16]:
                    add(ch, len(s0))
            elif len(s0) == len(py):
                for ch in self.chars.get(s0, "")[12:]:
                    add(ch, len(s0))

        # 6. Fallback raw completion if partial syllable (e.g. 'zh', 'sh', 'ch')
        if not res:
            for syl, chars in self.chars.items():
                if syl.startswith(py):
                    for ch in chars[:4]:
                        add(ch, len(py))
                    if len(res) >= 16:
                        break

        return res[:limit]


class XdoPipe:
    """Single persistent `xdotool -` stdin pipe: <3ms latency, zero fork/exec, zero zombies."""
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


_XDO = XdoPipe()


def xdo_send(cmd_line):
    _XDO.send(cmd_line)


class TouchKeyboard:
    def __init__(self):
        self.engine = PinyinEngine(DICT_PATH)
        self.zh_mode = True
        self.shifted = False
        self.caps_lock = False
        self.page = "alpha"   # "alpha" | "num" | "sym"
        self.ctrl_on = False
        self.alt_on = False
        self.buffer = ""
        self.cands = []
        self.expanded = False
        self.visible = True
        self.manual_hidden_for_obj = None
        self.auto_hide_timer = None
        self.last_focus_obj = None
        self.repeat_id = None
        self.longpress_id = None
        self.longpress_fired = False
        self.press_start_y = None
        self.swipe_active = False
        self.swipe_hint = None
        self.last_shift_t = 0.0

        self._load_css()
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
        self.win.get_style_context().add_class("kbd-root")

        # Key-preview floating bubble (click-through so dragging up never hits it!)
        self.preview = Gtk.Window(type=Gtk.WindowType.POPUP)
        self.preview.get_style_context().add_class("key-preview")
        self.preview.set_accept_focus(False)
        self.preview.set_sensitive(False)
        self.preview.set_decorated(False)
        self.preview_lbl = Gtk.Label(label="")
        self.preview_lbl.get_style_context().add_class("preview-lbl")
        self.preview.add(self.preview_lbl)
        self.preview_timer = None

        self.outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        self.win.add(self.outer)

        # Top candidate / quick-action bar
        self.bar_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        self.bar_box.get_style_context().add_class("kbd-bar")
        self.outer.pack_start(self.bar_box, False, False, 0)

        # Expanded candidate grid overlay (replaces keys when toggled)
        self.grid_scroll = Gtk.ScrolledWindow()
        self.grid_scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        self.grid_scroll.get_style_context().add_class("cand-grid-scroll")
        self.grid_flow = Gtk.FlowBox()
        self.grid_flow.set_selection_mode(Gtk.SelectionMode.NONE)
        self.grid_flow.set_max_children_per_line(6)
        self.grid_flow.set_min_children_per_line(4)
        self.grid_flow.set_row_spacing(8)
        self.grid_flow.set_column_spacing(8)
        self.grid_flow.set_margin_start(10)
        self.grid_flow.set_margin_end(10)
        self.grid_flow.set_margin_top(10)
        self.grid_flow.set_margin_bottom(10)
        self.grid_scroll.add(self.grid_flow)
        self.outer.pack_start(self.grid_scroll, True, True, 0)

        # Main keys container
        self.keys_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        self.keys_box.set_margin_start(8)
        self.keys_box.set_margin_end(8)
        self.keys_box.set_margin_top(10)
        self.keys_box.set_margin_bottom(12)
        self.outer.pack_start(self.keys_box, True, True, 0)

        self._position_window()
        self._render_bar()
        self._render_keys()
        self.grid_scroll.hide()
        self.win.show_all()
        self.grid_scroll.hide()

        GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGUSR1, self._on_toggle_sig)

        if "--hidden" in sys.argv:
            self.hide_kbd(manual=False)

        GLib.idle_add(self._init_atspi)

    def _init_atspi(self):
        """Watch AT-SPI2 focus events so tapping any editable box or terminal auto-opens the keyboard."""
        try:
            gi.require_version("Atspi", "2.0")
            from gi.repository import Atspi
            if Atspi.init() != 0:
                print("[kbd] atspi init non-zero", flush=True)
                return False

            editable_roles = {
                Atspi.Role.ENTRY,
                Atspi.Role.PASSWORD_TEXT,
                Atspi.Role.TERMINAL,
                Atspi.Role.TEXT,
                Atspi.Role.DOCUMENT_TEXT,
                Atspi.Role.PARAGRAPH,
            }
            always_editable = {
                Atspi.Role.PASSWORD_TEXT,
                Atspi.Role.TERMINAL,
            }

            def is_editable_target(acc):
                if acc is None:
                    return False
                try:
                    app = acc.get_application()
                    aname = (app.get_name() or "").lower() if app else ""
                    if "m1973-keyboard" in aname or "m1973_kbd" in aname:
                        return None  # Ignore own keyboard events
                    role = acc.get_role()
                    if role not in editable_roles:
                        return False
                    if role in always_editable:
                        return True
                    ss = acc.get_state_set()
                    return ss.contains(Atspi.StateType.EDITABLE)
                except Exception:
                    return False

            def cancel_auto_hide():
                if self.auto_hide_timer is not None:
                    GLib.source_remove(self.auto_hide_timer)
                    self.auto_hide_timer = None

            def schedule_auto_hide():
                cancel_auto_hide()
                def _do_hide():
                    self.auto_hide_timer = None
                    if self.visible and not self.buffer:
                        self.hide_kbd(manual=False)
                    return False
                self.auto_hide_timer = GLib.timeout_add(320, _do_hide)

            def on_focus(event):
                try:
                    src = event.source
                    focused = (event.detail1 == 1) if "state-changed" in event.type else True
                    res = is_editable_target(src)
                    if res is None:
                        return
                    if focused:
                        print(f"[atspi] FOCUS app={src.get_application().get_name() if src.get_application() else '?'} role={src.get_role_name()} edit={res}", flush=True)
                        if res:
                            cancel_auto_hide()
                            key = (src.get_application().get_name() if src.get_application() else "", src.get_name() or "", src.get_role())
                            self.last_focus_obj = key
                            if self.manual_hidden_for_obj == key:
                                return
                            if not self.visible:
                                GLib.idle_add(self.show_kbd)
                        else:
                            self.manual_hidden_for_obj = None
                            schedule_auto_hide()
                    else:
                        if res:
                            self.manual_hidden_for_obj = None
                            schedule_auto_hide()
                except Exception as e:
                    print(f"[atspi] err: {e}", flush=True)

            self._atspi_listener = Atspi.EventListener.new(on_focus)
            self._atspi_listener.register("object:state-changed:focused")
            self._atspi_listener.register("focus:")
            print("[kbd] AT-SPI2 auto-show listener active", flush=True)
        except Exception as e:
            print(f"[kbd] AT-SPI2 unavailable: {e}", flush=True)
        return False

    def _load_css(self):
        css = b"""
        window.kbd-root {
            background-color: #000000;
            border-top: 1px solid #242429;
        }
        window.key-preview {
            background-color: #2A2A30;
            border: 1px solid #404048;
            border-radius: 12px;
        }
        label.preview-lbl {
            color: #FFFFFF;
            font-family: "Noto Sans CJK SC", sans-serif;
            font-size: 46px;
            font-weight: 600;
            padding: 14px 26px;
        }
        .kbd-bar {
            background-color: #050506;
            border-bottom: 1px solid #1B1B1F;
            min-height: 108px;
            padding: 8px 10px;
        }
        label.py-chip {
            color: #C84B31;
            font-family: "DejaVu Sans Mono", monospace;
            font-size: 22px;
            font-weight: 700;
            padding: 0 8px;
        }
        button.bar-pill {
            background-color: #141417;
            background-image: none;
            border: 1px solid #222227;
            border-radius: 11px;
            color: #D8D7D2;
            font-family: "Noto Sans CJK SC", sans-serif;
            font-size: 21px;
            font-weight: 600;
            padding: 6px 8px;
            min-height: 54px;
            min-width: 56px;
            box-shadow: none;
            text-shadow: none;
        }
        button.bar-pill:active, button.bar-pill:hover {
            background-color: #242429;
            color: #FFFFFF;
        }
        button.bar-pill.mod-on {
            background-color: #ECEBE6;
            color: #0B0B0C;
            border-color: #ECEBE6;
        }
        button.cand-btn {
            background-color: transparent;
            background-image: none;
            border: none;
            border-radius: 12px;
            color: #ECEBE6;
            font-family: "Noto Sans CJK SC", sans-serif;
            font-size: 34px;
            font-weight: 500;
            padding: 8px 18px;
            min-height: 56px;
            box-shadow: none;
            text-shadow: none;
        }
        button.cand-btn.cand-first {
            background-color: #1B1B20;
            color: #FFFFFF;
            font-weight: 600;
        }
        button.cand-btn:active {
            background-color: #2C2C33;
        }
        button.cand-grid-btn {
            background-color: #16161A;
            background-image: none;
            border: 1px solid #222227;
            border-radius: 12px;
            color: #ECEBE6;
            font-family: "Noto Sans CJK SC", sans-serif;
            font-size: 34px;
            padding: 14px 8px;
            min-height: 76px;
            box-shadow: none;
            text-shadow: none;
        }
        button.cand-grid-btn:active {
            background-color: #2A2A32;
        }
        button.k {
            background-color: #1A1A1E;
            background-image: none;
            border: 1px solid #25252B;
            border-radius: 12px;
            color: #ECEBE6;
            font-family: "Noto Sans CJK SC", sans-serif;
            font-size: 34px;
            font-weight: 500;
            min-height: 102px;
            padding: 0;
            box-shadow: none;
            text-shadow: none;
        }
        button.k:active, button.k.pressed {
            background-color: #34343C;
            border-color: #484852;
        }
        button.k-fn {
            background-color: #111114;
            border-color: #1F1F24;
            color: #D0CFC9;
            font-size: 27px;
            font-weight: 600;
        }
        button.k-fn.active {
            background-color: #ECEBE6;
            border-color: #ECEBE6;
            color: #0B0B0C;
        }
        button.k-enter {
            background-color: #C84B31;
            border-color: #D1563C;
            color: #FFFFFF;
            font-size: 28px;
            font-weight: 700;
        }
        button.k-enter:active {
            background-color: #E05A3E;
        }
        button.k-space {
            font-size: 24px;
            color: #A6A5A0;
            letter-spacing: 1.5px;
        }
        label.k-sub {
            color: #84837E;
            font-family: "DejaVu Sans", sans-serif;
            font-size: 16px;
            font-weight: 600;
            margin-right: 9px;
            margin-top: 6px;
        }
        label.k-main {
            color: #ECEBE6;
            font-family: "Noto Sans CJK SC", sans-serif;
            font-size: 39px;
            font-weight: 500;
        }
        .cand-grid-scroll {
            background-color: #070708;
        }
        """
        prov = Gtk.CssProvider()
        prov.load_from_data(css)
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(), prov, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
        )

    def _position_window(self):
        scr = Gdk.Screen.get_default()
        sw = scr.get_width() if scr else 1080
        sh = scr.get_height() if scr else 2232
        if sw <= sh:
            # Portrait 1080x2232: sits flush above the 134px OLED Dock
            kw, kh = sw, 720
            kx, ky = 0, sh - 134 - kh
        else:
            kw, kh = min(sw - 120, 1400), 490
            kx, ky = (sw - kw) // 2, sh - 134 - kh
        self.win.set_default_size(kw, kh)
        self.win.set_size_request(kw, kh)
        self.win.move(kx, ky)
        self.win.resize(kw, kh)
        self._geom = (kx, ky, kx + kw, ky + kh)
        self._write_rect_file(self.visible)

    def _write_rect_file(self, active):
        try:
            if active and hasattr(self, "_geom"):
                with open(KBD_RECT_FILE, "w") as f:
                    f.write("%d %d %d %d\n" % self._geom)
            else:
                if os.path.exists(KBD_RECT_FILE):
                    os.unlink(KBD_RECT_FILE)
        except OSError:
            pass

    def _on_toggle_sig(self, *_):
        if self.visible:
            self.hide_kbd(manual=True)
        else:
            self.manual_hidden_for_obj = None
            self.show_kbd()
        return True

    def hide_kbd(self, manual=True):
        if manual and self.last_focus_obj is not None:
            self.manual_hidden_for_obj = self.last_focus_obj
        self.visible = False
        self._write_rect_file(False)
        self.buffer = ""
        self.cands = []
        self.expanded = False
        self.preview.hide()
        self.win.hide()

    def show_kbd(self):
        self.visible = True
        self._position_window()
        self._render_bar()
        self._render_keys()
        self.grid_scroll.hide()
        self.keys_box.show()
        self.win.show_all()
        self.grid_scroll.hide()
        self._write_rect_file(True)

    def _clear_box(self, box):
        for ch in list(box.get_children()):
            box.remove(ch)

    def _show_preview(self, widget, text):
        if not widget.get_realized():
            return
        try:
            self.preview_lbl.set_text(text)
            self.preview.show_all()
            try:
                import cairo
                pw_win = self.preview.get_window()
                if pw_win is not None:
                    pw_win.input_shape_combine_region(cairo.Region(), 0, 0)
            except Exception:
                pass
            origin = widget.get_window().get_origin()
            alloc = widget.get_allocation()
            pw, ph = self.preview.get_size()
            x = origin.x + alloc.x + (alloc.width - pw) // 2
            y = origin.y + alloc.y - ph - 12
            self.preview.move(max(6, x), max(6, y))
            if self.preview_timer is not None:
                GLib.source_remove(self.preview_timer)
            self.preview_timer = GLib.timeout_add(140, self._hide_preview)
        except Exception:
            pass

    def _hide_preview(self):
        self.preview.hide()
        self.preview_timer = None
        return False

    def _send_key(self, keysym):
        mods = []
        if self.ctrl_on:
            mods.append("ctrl")
        if self.alt_on:
            mods.append("alt")
        combo = "+".join(mods + [keysym]) if mods else keysym
        xdo_send(f"key --clearmodifiers {combo}")
        if mods:
            self.ctrl_on = False
            self.alt_on = False
            self._render_bar()

    def _send_text(self, text):
        if not text:
            return
        if self.ctrl_on or self.alt_on:
            if len(text) == 1:
                self._send_key(text.lower())
                return
        # Quote safely for `xdotool -` stdin parser
        if any(c in text for c in (" ", "\t", "\"", "'", "\\")):
            esc = text.replace("\\", "\\\\").replace("'", "'\\''")
            xdo_send(f"type --clearmodifiers --delay 0 '{esc}'")
        else:
            xdo_send(f"type --clearmodifiers --delay 0 {text}")

    def _commit_cand(self, text, consume_len):
        self._send_text(text)
        self.buffer = self.buffer[consume_len:]
        self.expanded = False
        if self.buffer:
            self.cands = self.engine.query(self.buffer)
            self.grid_scroll.hide()
            self.keys_box.show()
        else:
            self.cands = []
            self.grid_scroll.hide()
            self.keys_box.show()
        self._render_bar()

    def _render_bar(self):
        self._clear_box(self.bar_box)
        if self.buffer and self.zh_mode:
            segs = "'".join(self.engine.segment(self.buffer))
            py_lbl = Gtk.Label(label=segs)
            py_lbl.get_style_context().add_class("py-chip")
            py_lbl.set_xalign(0.0)
            self.bar_box.pack_start(py_lbl, False, False, 0)

            row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
            sc = Gtk.ScrolledWindow()
            sc.set_policy(Gtk.PolicyType.AUTOMATIC, Gtk.PolicyType.NEVER)
            cbox = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=4)
            for idx, (txt, clen) in enumerate(self.cands[:20]):
                b = Gtk.Button(label=txt)
                b.get_style_context().add_class("cand-btn")
                if idx == 0:
                    b.get_style_context().add_class("cand-first")
                b.connect("clicked", lambda _w, t=txt, c=clen: self._commit_cand(t, c))
                cbox.pack_start(b, False, False, 0)
            sc.add(cbox)
            row.pack_start(sc, True, True, 0)

            b_exp = Gtk.Button(label="▴" if self.expanded else "▾")
            b_exp.get_style_context().add_class("bar-pill")
            b_exp.connect("clicked", self._toggle_expand)
            row.pack_start(b_exp, False, False, 0)

            b_clr = Gtk.Button(label="✕")
            b_clr.get_style_context().add_class("bar-pill")
            b_clr.connect("clicked", lambda *_: self._clear_buffer())
            row.pack_start(b_clr, False, False, 0)

            self.bar_box.pack_start(row, True, True, 0)
        else:
            row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
            row.set_margin_top(14)
            row.set_margin_bottom(10)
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
            for lbl, act, active in actions:
                b = Gtk.Button(label=lbl)
                b.get_style_context().add_class("bar-pill")
                if active:
                    b.get_style_context().add_class("mod-on")
                b.connect("clicked", lambda _w, a=act: self._on_bar_action(a))
                row.pack_start(b, True, True, 0)
            self.bar_box.pack_start(row, True, True, 0)
        self.bar_box.show_all()

    def _on_bar_action(self, act):
        if act == "ctrl":
            self.ctrl_on = not self.ctrl_on
            self._render_bar()
        elif act == "alt":
            self.alt_on = not self.alt_on
            self._render_bar()
        elif act == "hide":
            self.hide_kbd()
        elif act.startswith("key:"):
            self._send_key(act[4:])

    def _clear_buffer(self):
        self.buffer = ""
        self.cands = []
        self.expanded = False
        self.grid_scroll.hide()
        self.keys_box.show()
        self._render_bar()

    def _toggle_expand(self, *_):
        self.expanded = not self.expanded
        if self.expanded and self.cands:
            self._clear_box(self.grid_flow)
            for txt, clen in self.cands:
                b = Gtk.Button(label=txt)
                b.get_style_context().add_class("cand-grid-btn")
                b.connect("clicked", lambda _w, t=txt, c=clen: self._commit_cand(t, c))
                self.grid_flow.add(b)
            self.keys_box.hide()
            self.grid_scroll.show_all()
        else:
            self.grid_scroll.hide()
            self.keys_box.show()
        self._render_bar()

    def _on_drag_begin(self, widget, ch, sub_hint):
        self.longpress_fired = False
        self.swipe_active = False
        if sub_hint:
            if self.longpress_id is not None:
                GLib.source_remove(self.longpress_id)

            def fire_lp():
                self.longpress_fired = True
                self.longpress_id = None
                self._show_preview(widget, sub_hint)
                self._emit_sub_hint(sub_hint)
                return False

            self.longpress_id = GLib.timeout_add(380, fire_lp)
        out_ch = ch.upper() if (self.shifted or self.caps_lock) and not self.zh_mode else ch
        self._show_preview(widget, out_ch)

    def _on_drag_update(self, widget, _ox, oy, ch, sub_hint):
        if not sub_hint or self.longpress_fired:
            return
        if oy <= -32.0 and not self.swipe_active:
            self.swipe_active = True
            if self.longpress_id is not None:
                GLib.source_remove(self.longpress_id)
                self.longpress_id = None
            self._show_preview(widget, sub_hint)
        elif oy > -18.0 and self.swipe_active:
            self.swipe_active = False
            out_ch = ch.upper() if (self.shifted or self.caps_lock) and not self.zh_mode else ch
            self._show_preview(widget, out_ch)

    def _on_drag_cancel(self, *_):
        if self.longpress_id is not None:
            GLib.source_remove(self.longpress_id)
            self.longpress_id = None
        self.longpress_fired = False
        self.swipe_active = False

    def _emit_sub_hint(self, sub_hint):
        if self.buffer:
            self._send_text(self.buffer)
            self._clear_buffer()
        self._send_text(sub_hint)

    def _on_drag_end(self, _widget, _ox, oy, ch, sub_hint):
        if self.longpress_id is not None:
            GLib.source_remove(self.longpress_id)
            self.longpress_id = None
        was_swipe = self.swipe_active or (sub_hint is not None and oy <= -32.0)
        self.swipe_active = False
        if self.longpress_fired:
            self.longpress_fired = False
            return
        if was_swipe and sub_hint:
            print(f"[kbd] swipe-up {ch} -> {sub_hint} (oy={oy:.1f})", flush=True)
            self._emit_sub_hint(sub_hint)
            return
        if self.zh_mode and not self.ctrl_on and not self.alt_on and not self.shifted and not self.caps_lock:
            self.buffer += ch.lower()
            self.cands = self.engine.query(self.buffer)
            self._render_bar()
        else:
            out_ch = ch.upper() if (self.shifted or self.caps_lock) else ch.lower()
            self._send_text(out_ch)
            if self.shifted and not self.caps_lock:
                self.shifted = False
                self._render_keys()

    def _on_backspace_press(self, *_):
        self._do_backspace()
        if self.repeat_id is not None:
            GLib.source_remove(self.repeat_id)
        self.repeat_id = GLib.timeout_add(380, self._start_bs_repeat)
        return False

    def _start_bs_repeat(self):
        self.repeat_id = GLib.timeout_add(65, self._do_backspace_repeat)
        return False

    def _do_backspace_repeat(self):
        self._do_backspace()
        return True

    def _on_backspace_release(self, *_):
        if self.repeat_id is not None:
            GLib.source_remove(self.repeat_id)
            self.repeat_id = None
        return False

    def _do_backspace(self):
        if self.buffer:
            self.buffer = self.buffer[:-1]
            self.cands = self.engine.query(self.buffer) if self.buffer else []
            if not self.buffer:
                self.expanded = False
                self.grid_scroll.hide()
                self.keys_box.show()
            self._render_bar()
        else:
            self._send_key("BackSpace")

    def _on_shift(self, *_):
        import time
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
        self._render_keys()

    def _on_space(self, *_):
        if self.buffer and self.zh_mode and self.cands:
            txt, clen = self.cands[0]
            self._commit_cand(txt, clen)
        else:
            self._send_text(" ")

    def _on_enter(self, *_):
        if self.buffer:
            # WeChat / coder convenience: Enter commits raw Latin pinyin cleanly
            raw = self.buffer
            self._clear_buffer()
            self._send_text(raw)
        else:
            self._send_key("Return")

    def _toggle_lang(self, *_):
        if self.buffer:
            self._send_text(self.buffer)
            self._clear_buffer()
        self.zh_mode = not self.zh_mode
        self.shifted = False
        self.caps_lock = False
        self.page = "alpha"
        self._render_bar()
        self._render_keys()

    def _make_alpha_btn(self, ch, sub_hint=None):
        disp = ch.upper() if (self.shifted or self.caps_lock) and not self.zh_mode else ch.upper()
        if not self.shifted and not self.caps_lock and not self.zh_mode:
            disp = ch.lower()
        btn = Gtk.Button()
        btn.get_style_context().add_class("k")
        if sub_hint:
            ov = Gtk.Overlay()
            lm = Gtk.Label(label=disp)
            lm.get_style_context().add_class("k-main")
            ov.add(lm)
            ls = Gtk.Label(label=sub_hint)
            ls.get_style_context().add_class("k-sub")
            ls.set_halign(Gtk.Align.END)
            ls.set_valign(Gtk.Align.START)
            ov.add_overlay(ls)
            btn.add(ov)
        else:
            lm = Gtk.Label(label=disp)
            lm.get_style_context().add_class("k-main")
            btn.add(lm)
        # Gtk.GestureDrag works reliably for BOTH X11 touchscreen sequences and mouse drags!
        gest = Gtk.GestureDrag.new(btn)
        gest.set_propagation_phase(Gtk.PropagationPhase.CAPTURE)
        gest.connect("drag-begin", lambda _g, _x, _y, w=btn, c=ch, d=sub_hint: self._on_drag_begin(w, c, d))
        gest.connect("drag-update", lambda _g, ox, oy, w=btn, c=ch, d=sub_hint: self._on_drag_update(w, ox, oy, c, d))
        gest.connect("drag-end", lambda _g, ox, oy, w=btn, c=ch, d=sub_hint: self._on_drag_end(w, ox, oy, c, d))
        gest.connect("cancel", self._on_drag_cancel)
        # Keep Python reference alive for lifetime of button
        btn._swipe_gest = gest
        return btn

    def _render_keys(self):
        self._clear_box(self.keys_box)

        if self.page == "alpha":
            r1 = [("q", "1"), ("w", "2"), ("e", "3"), ("r", "4"), ("t", "5"),
                  ("y", "6"), ("u", "7"), ("i", "8"), ("o", "9"), ("p", "0")]
            box1 = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=7)
            for ch, dh in r1:
                box1.pack_start(self._make_alpha_btn(ch, dh), True, True, 0)
            self.keys_box.pack_start(box1, True, True, 0)

            r2 = [("a", "@"), ("s", "#"), ("d", "$"), ("f", "%"), ("g", "&"),
                  ("h", "-"), ("j", "/"), ("k", "("), ("l", ")")]
            box2 = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=7)
            box2.set_margin_start(36)
            box2.set_margin_end(36)
            for ch, sh in r2:
                box2.pack_start(self._make_alpha_btn(ch, sh), True, True, 0)
            self.keys_box.pack_start(box2, True, True, 0)

            box3 = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=7)
            b_sh = Gtk.Button(label="⇪" if self.caps_lock else "⇧")
            b_sh.get_style_context().add_class("k")
            b_sh.get_style_context().add_class("k-fn")
            if self.shifted or self.caps_lock:
                b_sh.get_style_context().add_class("active")
            b_sh.set_size_request(116, -1)
            b_sh.connect("clicked", self._on_shift)
            box3.pack_start(b_sh, False, False, 0)

            r3 = [("z", "*"), ("x", "\""), ("c", "'"), ("v", ":"), ("b", ";"), ("n", "!"), ("m", "?")]
            for ch, sh in r3:
                box3.pack_start(self._make_alpha_btn(ch, sh), True, True, 0)

            b_bs = Gtk.Button(label="⌫")
            b_bs.get_style_context().add_class("k")
            b_bs.get_style_context().add_class("k-fn")
            b_bs.set_size_request(116, -1)
            b_bs.connect("button-press-event", self._on_backspace_press)
            b_bs.connect("button-release-event", self._on_backspace_release)
            box3.pack_start(b_bs, False, False, 0)
            self.keys_box.pack_start(box3, True, True, 0)

            box4 = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=7)
            b_num = Gtk.Button(label="123")
            b_num.get_style_context().add_class("k")
            b_num.get_style_context().add_class("k-fn")
            b_num.set_size_request(116, -1)
            b_num.connect("clicked", lambda *_: self._set_page("num"))
            box4.pack_start(b_num, False, False, 0)

            comma = "，" if self.zh_mode else ","
            b_cm = Gtk.Button(label=comma)
            b_cm.get_style_context().add_class("k")
            b_cm.get_style_context().add_class("k-fn")
            b_cm.set_size_request(86, -1)
            b_cm.connect("clicked", lambda _w, c=comma: self._send_text(c))
            box4.pack_start(b_cm, False, False, 0)

            b_lang = Gtk.Button(label="中" if self.zh_mode else "EN")
            b_lang.get_style_context().add_class("k")
            b_lang.get_style_context().add_class("k-fn")
            b_lang.set_size_request(88, -1)
            b_lang.connect("clicked", self._toggle_lang)
            box4.pack_start(b_lang, False, False, 0)

            b_sp = Gtk.Button(label="拼 音" if self.zh_mode else "English")
            b_sp.get_style_context().add_class("k")
            b_sp.get_style_context().add_class("k-space")
            b_sp.connect("clicked", self._on_space)
            box4.pack_start(b_sp, True, True, 0)

            dot = "。" if self.zh_mode else "."
            b_dt = Gtk.Button(label=dot)
            b_dt.get_style_context().add_class("k")
            b_dt.get_style_context().add_class("k-fn")
            b_dt.set_size_request(86, -1)
            b_dt.connect("clicked", lambda _w, d=dot: self._send_text(d))
            box4.pack_start(b_dt, False, False, 0)

            b_ent = Gtk.Button(label="确认" if self.buffer else "回车")
            b_ent.get_style_context().add_class("k")
            b_ent.get_style_context().add_class("k-enter")
            b_ent.set_size_request(146, -1)
            b_ent.connect("clicked", self._on_enter)
            box4.pack_start(b_ent, False, False, 0)
            self.keys_box.pack_start(box4, True, True, 0)

        else:
            if self.page == "num":
                rows = [
                    ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
                    ["-", "/", ":", ";", "(", ")", "¥", "&", "@", "\""],
                    ["符号", ".", ",", "?", "!", "'", "_", "=", "⌫"],
                ]
            else:
                rows = [
                    ["[", "]", "{", "}", "#", "%", "^", "*", "+", "="],
                    ["\\", "|", "~", "<", ">", "$", "`", "·", "、", "："],
                    ["123", "，", "。", "？", "！", "“", "”", "；", "⌫"],
                ]
            for r_idx, row in enumerate(rows):
                bx = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=7)
                for lbl in row:
                    b = Gtk.Button(label=lbl)
                    b.get_style_context().add_class("k")
                    if lbl == "⌫":
                        b.get_style_context().add_class("k-fn")
                        b.set_size_request(116, -1)
                        b.connect("button-press-event", self._on_backspace_press)
                        b.connect("button-release-event", self._on_backspace_release)
                        bx.pack_start(b, False, False, 0)
                    elif lbl in ("符号", "123"):
                        b.get_style_context().add_class("k-fn")
                        b.set_size_request(116, -1)
                        tgt = "sym" if lbl == "符号" else "num"
                        b.connect("clicked", lambda _w, t=tgt: self._set_page(t))
                        bx.pack_start(b, False, False, 0)
                    else:
                        b.connect("clicked", lambda _w, t=lbl: self._send_text(t))
                        bx.pack_start(b, True, True, 0)
                self.keys_box.pack_start(bx, True, True, 0)

            box4 = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=7)
            b_abc = Gtk.Button(label="返回")
            b_abc.get_style_context().add_class("k")
            b_abc.get_style_context().add_class("k-fn")
            b_abc.set_size_request(146, -1)
            b_abc.connect("clicked", lambda *_: self._set_page("alpha"))
            box4.pack_start(b_abc, False, False, 0)

            b_sp = Gtk.Button(label="空格")
            b_sp.get_style_context().add_class("k")
            b_sp.get_style_context().add_class("k-space")
            b_sp.connect("clicked", lambda *_: self._send_text(" "))
            box4.pack_start(b_sp, True, True, 0)

            b_ent = Gtk.Button(label="回车")
            b_ent.get_style_context().add_class("k")
            b_ent.get_style_context().add_class("k-enter")
            b_ent.set_size_request(146, -1)
            b_ent.connect("clicked", self._on_enter)
            box4.pack_start(b_ent, False, False, 0)
            self.keys_box.pack_start(box4, True, True, 0)

        self.keys_box.show_all()

    def _set_page(self, page):
        if self.buffer:
            self._send_text(self.buffer)
            self._clear_buffer()
        self.page = page
        self._render_keys()


def main():
    TouchKeyboard()
    Gtk.main()


if __name__ == "__main__":
    main()
