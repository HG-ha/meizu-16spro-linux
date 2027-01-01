#!/usr/bin/env python3
"""
Hardware button daemon + Flagship OLED Quick-Action Power Sheet for Meizu 16s Pro (m1973).
Reads real Linux evdev events from:
  - pm8941_pwrkey (KEY_POWER = 116)
  - pm8941_resin  (KEY_VOLUMEDOWN = 114)
  - gpio-keys     (KEY_VOLUMEUP = 115)

Features:
  - Power short press       : Pure #000000 OLED blackout / wake (or close open menu)
  - Power long press (>=.65s) / Dock red button (SIGUSR1)
                            : Sleek 2x2 OLED Control Sheet with live telemetry
                              (触控键盘 / 纯黑息屏 / 重启手机 / 关机 + 关闭当前窗口)
  - Volume Up / Down        : Adjust tracked software volume (0-100%) + OLED toast HUD
                              (or wake from OLED blackout immediately)
  - Vol Up + Vol Down chord : Toggle Onboard touch keyboard
  - OLED Blackout           : Override-redirect POPUP painting pure #000000 above all panels
                              with hidden cursor & 350ms touch debounce.
"""
import glob
import math
import os
import select
import struct
import subprocess
import threading
import time

os.environ.setdefault("DISPLAY", ":0")
os.environ.setdefault("HOME", "/root")
os.environ.setdefault("XDG_RUNTIME_DIR", "/tmp/runtime-root")

EVENT_FMT = "<qqHHi"
EVENT_SIZE = struct.calcsize(EVENT_FMT)
EV_KEY = 0x01
KEY_VOLUMEDOWN = 114
KEY_VOLUMEUP = 115
KEY_POWER = 116

TARGET_KEYWORDS = ("pwrkey", "resin", "gpio-keys", "pon", "volume", "power")
STATE_FILE = "/tmp/m1973_volume"


def inject_dbus_env():
    if os.environ.get("DBUS_SESSION_BUS_ADDRESS"):
        return
    try:
        out = subprocess.check_output(["pidof", "xfce4-session"], text=True).strip()
        pid = out.split()[0]
        with open(f"/proc/{pid}/environ", "rb") as f:
            for item in f.read().split(b"\x00"):
                if item.startswith(b"DBUS_SESSION_BUS_ADDRESS="):
                    os.environ["DBUS_SESSION_BUS_ADDRESS"] = item.split(b"=", 1)[1].decode()
                    return
    except Exception:
        pass


def open_key_devices():
    devs = {}
    for sys_name in sorted(glob.glob("/sys/class/input/event*/device/name")):
        try:
            with open(sys_name, "r", encoding="utf-8", errors="replace") as f:
                name = f.read().strip()
        except OSError:
            continue
        low = name.lower()
        if any(k in low for k in TARGET_KEYWORDS):
            ev_name = sys_name.split("/")[4]
            dev_path = f"/dev/input/{ev_name}"
            if os.path.exists(dev_path):
                try:
                    fd = os.open(dev_path, os.O_RDONLY | os.O_NONBLOCK)
                    devs[fd] = (dev_path, name)
                    print(f"[hw-btn] listening on {dev_path} ({name})", flush=True)
                except OSError as e:
                    print(f"[hw-btn] open {dev_path} failed: {e}", flush=True)
    return devs


def read_volume():
    try:
        with open(STATE_FILE, "r") as f:
            return max(0, min(100, int(f.read().strip())))
    except Exception:
        return 60


def write_volume(val):
    val = max(0, min(100, val))
    try:
        with open(STATE_FILE, "w") as f:
            f.write(str(val))
    except OSError:
        pass
    for cmd in (
        ["pactl", "set-sink-volume", "@DEFAULT_SINK@", f"{val}%"],
        ["amixer", "-q", "sset", "Master", f"{val}%"],
    ):
        try:
            subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except OSError:
            pass
    return val


def read_telemetry():
    # Live honest telemetry (never fakes missing sensors)
    ram_txt = "--"
    try:
        info = {}
        with open("/proc/meminfo") as f:
            for line in f:
                parts = line.split()
                if len(parts) >= 2:
                    info[parts[0].rstrip(":")] = int(parts[1])
        tot = info.get("MemTotal", 0)
        avail = info.get("MemAvailable", 0)
        if tot > 0:
            used_gb = (tot - avail) / 1048576.0
            tot_gb = tot / 1048576.0
            ram_txt = f"内存 {used_gb:.1f}/{tot_gb:.1f}G"
    except Exception:
        pass

    up_txt = "--"
    try:
        with open("/proc/uptime") as f:
            sec = int(float(f.read().split()[0]))
        h, m = divmod(sec // 60, 60)
        up_txt = f"运行 {h}h{m}m" if h else f"运行 {m}m"
    except Exception:
        pass

    temp_txt = None
    for tp in sorted(glob.glob("/sys/class/thermal/thermal_zone*/temp")):
        try:
            with open(tp) as f:
                mv = int(f.read().strip())
            c = mv / 1000.0 if mv > 200 else float(mv)
            if 10.0 < c < 110.0:
                temp_txt = f"{c:.0f}°C"
                break
        except Exception:
            continue

    batt_txt = None
    vbat_uv = None
    usb_uv = None
    for vp in glob.glob("/sys/bus/iio/devices/iio:device*/in_voltage_vbat_sns_input"):
        try:
            with open(vp) as f:
                vbat_uv = int(f.read().strip())
            break
        except Exception:
            continue
    for up in glob.glob("/sys/bus/iio/devices/iio:device*/in_voltage_usb_in_v_div_16_input"):
        try:
            with open(up) as f:
                usb_uv = int(f.read().strip())
            break
        except Exception:
            continue
    if vbat_uv is not None and 2500000 <= vbat_uv <= 4600000:
        v = vbat_uv / 1000000.0
        tag = "⚡" if (usb_uv is not None and usb_uv >= 4000000) else "电池"
        batt_txt = f"{tag} {v:.2f}V"

    items = [ram_txt, up_txt]
    if batt_txt:
        items.append(batt_txt)
    if temp_txt:
        items.append(f"温度 {temp_txt}")
    return items


def run_ui():
    import cairo
    import gi
    gi.require_version("Gtk", "3.0")
    gi.require_version("Gdk", "3.0")
    from gi.repository import Gdk, GLib, Gtk

    css = b"""
    window.hud-pill {
        background-color: #0E0E10;
        border: 1px solid #26262A;
        color: #ECEBE6;
    }
    window.hud-pill.composited {
        background-color: rgba(14, 14, 16, 0.95);
        border-radius: 20px;
    }
    window.power-sheet {
        background-color: #0C0C0E;
        border: 1px solid #26262A;
    }
    window.power-sheet.composited {
        background-color: rgba(12, 12, 14, 0.97);
        border-radius: 26px;
    }
    window.blackout {
        background-color: #000000;
    }
    label.hud-text {
        color: #ECEBE6;
        font-family: "Noto Sans CJK SC", sans-serif;
        font-size: 26px;
        font-weight: 600;
    }
    label.sheet-brand {
        color: #ECEBE6;
        font-family: "Noto Sans CJK SC", sans-serif;
        font-size: 32px;
        font-weight: 600;
        letter-spacing: 0.8px;
    }
    label.sheet-meta {
        color: #787772;
        font-family: "Noto Sans CJK SC", sans-serif;
        font-size: 16px;
        letter-spacing: 1.4px;
    }
    label.chip {
        background-color: #151518;
        border: 1px solid #232327;
        border-radius: 12px;
        color: #B4B3AE;
        font-family: "Noto Sans CJK SC", sans-serif;
        font-size: 18px;
        padding: 6px 14px;
    }
    label.tile-title {
        color: #ECEBE6;
        font-family: "Noto Sans CJK SC", sans-serif;
        font-size: 24px;
        font-weight: 600;
    }
    label.tile-sub {
        color: #84837E;
        font-family: "Noto Sans CJK SC", sans-serif;
        font-size: 17px;
    }
    button.tile {
        background-color: #141417;
        background-image: none;
        border: 1px solid #232327;
        border-radius: 18px;
        padding: 20px 14px 18px 14px;
        box-shadow: none;
        text-shadow: none;
    }
    button.tile:hover, button.tile:active {
        background-color: #1F1F24;
        border-color: #3A3A42;
    }
    button.tile-power:hover, button.tile-power:active {
        background-color: #211311;
        border-color: #7D3226;
    }
    button.bar-btn {
        background-color: #141417;
        background-image: none;
        border: 1px solid #232327;
        border-radius: 16px;
        color: #ECEBE6;
        font-family: "Noto Sans CJK SC", sans-serif;
        font-size: 24px;
        font-weight: 600;
        padding: 18px 22px;
        box-shadow: none;
        text-shadow: none;
    }
    button.bar-btn:hover, button.bar-btn:active {
        background-color: #1F1F24;
        border-color: #3A3A42;
    }
    button.bar-cancel {
        background-color: #09090B;
        background-image: none;
        border: 1px solid #1D1D21;
        border-radius: 16px;
        color: #8C8B86;
        font-family: "Noto Sans CJK SC", sans-serif;
        font-size: 24px;
        font-weight: 600;
        padding: 16px 22px;
        box-shadow: none;
        text-shadow: none;
    }
    button.bar-cancel:hover, button.bar-cancel:active {
        background-color: #161619;
        color: #ECEBE6;
    }
    separator.sheet-sep {
        background-color: #202024;
        min-height: 1px;
    }
    progressbar trough {
        min-height: 6px;
        border-radius: 3px;
        background-color: #202024;
    }
    progressbar progress {
        min-height: 6px;
        border-radius: 3px;
        background-image: none;
        background-color: #ECEBE6;
    }
    """
    provider = Gtk.CssProvider()
    provider.load_from_data(css)
    screen = Gdk.Screen.get_default()
    Gtk.StyleContext.add_provider_for_screen(
        screen, provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
    )

    def apply_surface_mode(win):
        if screen is not None and screen.is_composited():
            vis = screen.get_rgba_visual()
            if vis is not None:
                win.set_visual(vis)
                win.set_app_paintable(True)
                win.get_style_context().add_class("composited")

    def make_vector_icon(kind, color_rgb, bg_rgb):
        da = Gtk.DrawingArea()
        da.set_size_request(56, 56)

        def on_draw(_w, cr):
            cr.set_antialias(cairo.ANTIALIAS_BEST)
            cx, cy = 28.0, 28.0
            # Soft tinted circular medallion
            cr.set_source_rgba(*bg_rgb, 0.95)
            cr.arc(cx, cy, 24.0, 0, 2 * math.pi)
            cr.fill()
            cr.set_source_rgba(*color_rgb, 0.12)
            cr.set_line_width(1.9)
            cr.arc(cx, cy, 24.0, 0, 2 * math.pi)
            cr.stroke()

            cr.set_source_rgba(*color_rgb, 1.0)
            cr.set_line_width(2.2)
            cr.set_line_cap(cairo.LINE_CAP_ROUND)
            cr.set_line_join(cairo.LINE_JOIN_ROUND)

            if kind == "osk":
                # Clean rounded keyboard outline + key dots
                x0, y0, w, h, r = cx - 12, cy - 8, 24, 16, 3.0
                cr.new_sub_path()
                cr.arc(x0 + w - r, y0 + r, r, -math.pi / 2, 0)
                cr.arc(x0 + w - r, y0 + h - r, r, 0, math.pi / 2)
                cr.arc(x0 + r, y0 + h - r, r, math.pi / 2, math.pi)
                cr.arc(x0 + r, y0 + r, r, math.pi, 3 * math.pi / 2)
                cr.close_path()
                cr.stroke()
                for kx in (-7, -2.5, 2.5, 7):
                    cr.move_to(cx + kx, cy - 2.5)
                    cr.line_to(cx + kx, cy - 2.5)
                cr.stroke()
                cr.move_to(cx - 6.5, cy + 3.0)
                cr.line_to(cx + 6.5, cy + 3.0)
                cr.stroke()
            elif kind == "sleep":
                # Crisp crescent moon
                cr.arc(cx + 1.5, cy, 9.5, math.radians(52), math.radians(312))
                cr.arc_negative(cx + 5.8, cy - 2.2, 7.6, math.radians(280), math.radians(82))
                cr.close_path()
                cr.stroke()
            elif kind == "reboot":
                # Circular arrow
                cr.arc(cx, cy, 9.5, math.radians(-55), math.radians(235))
                cr.stroke()
                ax = cx + 9.5 * math.cos(math.radians(-55))
                ay = cy + 9.5 * math.sin(math.radians(-55))
                cr.move_to(ax - 5.2, ay - 0.8)
                cr.line_to(ax + 0.5, ay + 1.0)
                cr.line_to(ax - 0.8, ay - 4.8)
                cr.stroke()
            elif kind == "power":
                # Classic hardware power glyph
                cr.arc(cx, cy + 1.0, 9.5, math.radians(-52), math.radians(232))
                cr.stroke()
                cr.move_to(cx, cy - 11.0)
                cr.line_to(cx, cy - 0.5)
                cr.stroke()
            return False

        da.connect("draw", on_draw)
        return da

    state = {"toast_timer": None, "blackout": None, "blackout_at": 0.0, "menu": None, "vol": read_volume()}

    # Toast HUD pill
    toast = Gtk.Window(type=Gtk.WindowType.POPUP)
    toast.get_style_context().add_class("hud-pill")
    apply_surface_mode(toast)
    toast.set_keep_above(True)
    toast.set_decorated(False)
    toast.set_resizable(False)
    tbox = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
    tbox.set_margin_start(30)
    tbox.set_margin_end(30)
    tbox.set_margin_top(16)
    tbox.set_margin_bottom(18)
    tlabel = Gtk.Label(label="")
    tlabel.get_style_context().add_class("hud-text")
    tbar = Gtk.ProgressBar()
    tbar.set_size_request(320, 10)
    tbox.pack_start(tlabel, False, False, 0)
    tbox.pack_start(tbar, False, False, 0)
    toast.add(tbox)

    def hide_toast():
        toast.hide()
        state["toast_timer"] = None
        return False

    def show_toast(text, frac=None):
        tlabel.set_text(text)
        if frac is None:
            tbar.hide()
        else:
            tbar.set_fraction(max(0.0, min(1.0, frac)))
            tbar.show()
        toast.show_all()
        if frac is None:
            tbar.hide()
        w, _ = toast.get_size()
        sw = screen.get_width() if screen is not None else 1080
        toast.move((sw - max(w, 380)) // 2, 100)
        if state["toast_timer"] is not None:
            GLib.source_remove(state["toast_timer"])
        state["toast_timer"] = GLib.timeout_add(1600, hide_toast)

    def toggle_osk(*_):
        inject_dbus_env()
        subprocess.Popen(["/usr/local/bin/toggle_osk.sh"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def close_active_win(*_):
        close_menu()
        # Never close desktop wallpaper (xfdesktop), panel/dock, or OSK when no app window is focused!
        try:
            wid = subprocess.check_output(["xdotool", "getactivewindow"], text=True, stderr=subprocess.DEVNULL).strip()
            if not wid:
                show_toast("当前没有可关闭的窗口", None)
                return
            wcls = ""
            try:
                wcls = subprocess.check_output(
                    ["xdotool", "getwindowclassname", wid], text=True, stderr=subprocess.DEVNULL
                ).strip().lower()
            except Exception:
                pass
            wname = ""
            try:
                wname = subprocess.check_output(
                    ["xdotool", "getwindowname", wid], text=True, stderr=subprocess.DEVNULL
                ).strip().lower()
            except Exception:
                pass
            protected = ("xfdesktop", "xfce4-panel", "m1973-keyboard", "hw_buttons", "desktop", "桌面")
            if any(p in wcls for p in protected) or wname in ("desktop", "桌面", "m1973-keyboard"):
                show_toast("当前没有可关闭的窗口", None)
                return
            subprocess.Popen(["xdotool", "windowclose", wid], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except Exception:
            show_toast("当前没有可关闭的窗口", None)

    def close_menu(*_):
        if state["menu"] is not None:
            state["menu"].destroy()
            state["menu"] = None

    def wake_blackout(*_):
        if state["blackout"] is not None:
            if time.monotonic() - state.get("blackout_at", 0.0) < 0.35:
                return
            state["blackout"].destroy()
            state["blackout"] = None

    def enter_blackout(*_):
        close_menu()
        toast.hide()
        if state["blackout"] is not None:
            state["blackout"].destroy()
            state["blackout"] = None
            return
        sw = screen.get_width() if screen is not None else 1080
        sh = screen.get_height() if screen is not None else 2232
        win = Gtk.Window(type=Gtk.WindowType.POPUP)
        win.get_style_context().add_class("blackout")
        win.set_decorated(False)
        win.set_app_paintable(True)
        win.set_default_size(sw, sh)
        win.set_size_request(sw, sh)
        win.move(0, 0)
        win.resize(sw, sh)
        win.add_events(
            Gdk.EventMask.BUTTON_PRESS_MASK
            | Gdk.EventMask.TOUCH_MASK
            | Gdk.EventMask.KEY_PRESS_MASK
        )

        def on_draw(_w, cr):
            cr.set_source_rgb(0.0, 0.0, 0.0)
            cr.paint()
            return True

        win.connect("draw", on_draw)
        win.connect("button-press-event", lambda *_: (wake_blackout(), True)[1])
        win.connect("touch-event", lambda *_: (wake_blackout(), True)[1])
        win.connect("key-press-event", lambda *_: (wake_blackout(), True)[1])
        state["blackout_at"] = time.monotonic()
        win.show_all()
        gdk_win = win.get_window()
        if gdk_win is not None:
            gdk_win.move_resize(0, 0, sw, sh)
            gdk_win.raise_()
            blank = Gdk.Cursor.new_for_display(gdk_win.get_display(), Gdk.CursorType.BLANK_CURSOR)
            gdk_win.set_cursor(blank)
        win.present()
        state["blackout"] = win

    def make_tile(icon_kind, color_rgb, bg_rgb, title, sub, css_cls, cb):
        btn = Gtk.Button()
        btn.get_style_context().add_class("tile")
        btn.get_style_context().add_class(css_cls)
        vbox = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        vbox.set_halign(Gtk.Align.CENTER)
        icon = make_vector_icon(icon_kind, color_rgb, bg_rgb)
        icon.set_halign(Gtk.Align.CENTER)
        l_title = Gtk.Label(label=title)
        l_title.get_style_context().add_class("tile-title")
        l_sub = Gtk.Label(label=sub)
        l_sub.get_style_context().add_class("tile-sub")
        vbox.pack_start(icon, False, False, 2)
        vbox.pack_start(l_title, False, False, 0)
        vbox.pack_start(l_sub, False, False, 0)
        btn.add(vbox)
        btn.connect("clicked", cb)
        return btn

    def toggle_power_menu():
        if state["blackout"] is not None:
            wake_blackout()
            return
        if state["menu"] is not None:
            close_menu()
            return
        win = Gtk.Window(type=Gtk.WindowType.TOPLEVEL)
        win.get_style_context().add_class("power-sheet")
        apply_surface_mode(win)
        win.set_decorated(False)
        win.set_keep_above(True)
        win.set_skip_taskbar_hint(True)
        win.set_position(Gtk.WindowPosition.CENTER)
        win.set_size_request(860, -1)

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=16)
        root.set_margin_start(32)
        root.set_margin_end(32)
        root.set_margin_top(28)
        root.set_margin_bottom(28)

        # Header
        hdr = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        l_brand = Gtk.Label(label="魅族 16s Pro")
        l_brand.get_style_context().add_class("sheet-brand")
        l_meta = Gtk.Label(label="MAINLINE LINUX 7.4  ·  SM8150-AC")
        l_meta.get_style_context().add_class("sheet-meta")
        hdr.pack_start(l_brand, False, False, 0)
        hdr.pack_start(l_meta, False, False, 0)
        root.pack_start(hdr, False, False, 0)

        # Live telemetry chips
        chips = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        chips.set_halign(Gtk.Align.CENTER)
        for text in read_telemetry():
            cl = Gtk.Label(label=text)
            cl.get_style_context().add_class("chip")
            chips.pack_start(cl, False, False, 0)
        root.pack_start(chips, False, False, 2)

        sep = Gtk.Separator(orientation=Gtk.Orientation.HORIZONTAL)
        sep.get_style_context().add_class("sheet-sep")
        root.pack_start(sep, False, False, 0)

        # Tactile 2x2 action grid
        grid = Gtk.Grid()
        grid.set_row_spacing(14)
        grid.set_column_spacing(14)
        grid.set_column_homogeneous(True)
        grid.set_row_homogeneous(True)

        FG_INK = (0.925, 0.922, 0.902)   # #ECEBE6 warm off-white
        BG_MED = (0.114, 0.114, 0.129)   # #1D1D21 matte graphite
        FG_VERM = (0.784, 0.294, 0.192)  # #C84B31 Leica vermilion (power only)
        BG_VERM = (0.145, 0.086, 0.078)  # #251614 dark vermilion medallion

        t_osk = make_tile(
            "osk", FG_INK, BG_MED,
            "触控键盘", "唤起 / 隐藏", "tile-osk",
            lambda *_: (close_menu(), toggle_osk()),
        )
        t_sleep = make_tile(
            "sleep", FG_INK, BG_MED,
            "纯黑息屏", "点按或按键唤醒", "tile-sleep",
            enter_blackout,
        )
        def do_reboot(*_):
            close_menu()
            subprocess.Popen(["sh", "-c", "sync; /sbin/reboot -f || /bin/busybox reboot -f || echo b > /proc/sysrq-trigger"])

        def do_poweroff(*_):
            close_menu()
            subprocess.Popen(["sh", "-c", "sync; /sbin/poweroff -f || /bin/busybox poweroff -f || echo o > /proc/sysrq-trigger"])

        t_reboot = make_tile(
            "reboot", FG_INK, BG_MED,
            "重启回 Flyme", "长按音量+进 Linux", "tile-reboot",
            do_reboot,
        )
        t_power = make_tile(
            "power", FG_VERM, BG_VERM,
            "关机", "Power Off", "tile-power",
            do_poweroff,
        )
        grid.attach(t_osk, 0, 0, 1, 1)
        grid.attach(t_sleep, 1, 0, 1, 1)
        grid.attach(t_reboot, 0, 1, 1, 1)
        grid.attach(t_power, 1, 1, 1, 1)
        root.pack_start(grid, False, False, 2)

        # Quick safe window close (replaces tiny x buttons on top bar!)
        b_close = Gtk.Button(label="关闭当前窗口")
        b_close.get_style_context().add_class("bar-btn")
        b_close.connect("clicked", close_active_win)
        root.pack_start(b_close, False, False, 0)

        b_cancel = Gtk.Button(label="取消")
        b_cancel.get_style_context().add_class("bar-cancel")
        b_cancel.connect("clicked", close_menu)
        root.pack_start(b_cancel, False, False, 0)

        win.add(root)
        win.connect("destroy", lambda *_: state.__setitem__("menu", None))
        win.show_all()
        state["menu"] = win

    def on_key(code):
        if code == KEY_POWER:
            # Short press: lock (blackout) / wake (or close open menu)
            if state["blackout"] is not None:
                print("[hw-btn] KEY_POWER short -> wake", flush=True)
                GLib.idle_add(wake_blackout)
            elif state["menu"] is not None:
                print("[hw-btn] KEY_POWER short -> close menu", flush=True)
                GLib.idle_add(close_menu)
            else:
                print("[hw-btn] KEY_POWER short -> OLED blackout", flush=True)
                GLib.idle_add(enter_blackout)
        elif code == -2:
            # Long press (>=0.65s): wake if blacked out & open 2x2 OLED Control Sheet
            print("[hw-btn] KEY_POWER long -> control sheet", flush=True)
            if state["blackout"] is not None:
                GLib.idle_add(wake_blackout)
            GLib.idle_add(toggle_power_menu)
        elif state["blackout"] is not None:
            GLib.idle_add(wake_blackout)
        elif code == KEY_VOLUMEUP:
            state["vol"] = write_volume(state["vol"] + 5)
            print(f"[hw-btn] KEY_VOLUMEUP -> {state['vol']}%", flush=True)
            GLib.idle_add(show_toast, f"音量  {state['vol']}%", state["vol"] / 100.0)
        elif code == KEY_VOLUMEDOWN:
            state["vol"] = write_volume(state["vol"] - 5)
            print(f"[hw-btn] KEY_VOLUMEDOWN -> {state['vol']}%", flush=True)
            GLib.idle_add(show_toast, f"音量  {state['vol']}%", state["vol"] / 100.0)
        elif code == -1:
            print("[hw-btn] VOL CHORD -> toggle OSK", flush=True)
            GLib.idle_add(toggle_osk)
            GLib.idle_add(show_toast, "切换触控键盘", None)

    def reader():
        devs = {}
        pressed = set()
        chord_fired = False
        pwr_timer = [None]
        pwr_long_fired = [False]

        def fire_pwr_long():
            if KEY_POWER in pressed and not pwr_long_fired[0]:
                pwr_long_fired[0] = True
                on_key(-2)

        while True:
            if not devs:
                devs = open_key_devices()
                if not devs:
                    time.sleep(2.0)
                    continue
            try:
                rlist, _, _ = select.select(list(devs.keys()), [], [], 1.0)
            except Exception:
                for fd in list(devs.keys()):
                    try:
                        os.close(fd)
                    except OSError:
                        pass
                devs.clear()
                continue
            for fd in rlist:
                try:
                    data = os.read(fd, EVENT_SIZE * 16)
                except OSError:
                    continue
                for off in range(0, len(data) - (len(data) % EVENT_SIZE), EVENT_SIZE):
                    _, _, ev_type, code, value = struct.unpack_from(EVENT_FMT, data, off)
                    if ev_type != EV_KEY:
                        continue
                    if code not in (KEY_POWER, KEY_VOLUMEUP, KEY_VOLUMEDOWN):
                        continue
                    if value == 1:
                        pressed.add(code)
                        if code == KEY_POWER:
                            pwr_long_fired[0] = False
                            if pwr_timer[0] is not None:
                                pwr_timer[0].cancel()
                            tm = threading.Timer(0.65, fire_pwr_long)
                            tm.daemon = True
                            pwr_timer[0] = tm
                            tm.start()
                        elif KEY_VOLUMEUP in pressed and KEY_VOLUMEDOWN in pressed:
                            chord_fired = True
                            on_key(-1)
                    elif value == 0:
                        if code == KEY_POWER:
                            pressed.discard(code)
                            if pwr_timer[0] is not None:
                                pwr_timer[0].cancel()
                                pwr_timer[0] = None
                            if not pwr_long_fired[0]:
                                on_key(KEY_POWER)
                            pwr_long_fired[0] = False
                            continue
                        if code in (KEY_VOLUMEUP, KEY_VOLUMEDOWN) and chord_fired:
                            pressed.discard(code)
                            if KEY_VOLUMEUP not in pressed and KEY_VOLUMEDOWN not in pressed:
                                chord_fired = False
                            continue
                        pressed.discard(code)
                        on_key(code)

    # Allow Dock power button to open the same sleek 2x2 OLED Control Sheet via SIGUSR1
    import signal
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGUSR1, lambda *_: (toggle_power_menu(), True)[1])

    t = threading.Thread(target=reader, daemon=True)
    t.start()
    Gtk.main()


if __name__ == "__main__":
    run_ui()
