#!/usr/bin/env python3
"""
Hardware button daemon for Meizu 16s Pro (m1973) on Mainline Linux 7.4.
Reads real Linux evdev events from:
  - pm8941_pwrkey (KEY_POWER = 116)
  - pm8941_resin  (KEY_VOLUMEDOWN = 114)
  - gpio-keys     (KEY_VOLUMEUP = 115)

Actions (honest & OLED-safe under simple-framebuffer):
  - Power short press       : Toggle sleek OLED Power/Quick-Action menu
                              (On-screen Keyboard, OLED Blackout Sleep, Reboot, Power Off)
  - Volume Up / Down        : Adjust tracked software volume (0-100%) + OLED toast HUD
                              (also runs amixer/pactl if audio device is available)
  - Vol Up + Vol Down chord : Toggle on-screen touch keyboard (onboard)
"""
import glob
import os
import select
import struct
import subprocess
import sys
import threading
import time

os.environ.setdefault("DISPLAY", ":0")
os.environ.setdefault("HOME", "/root")
os.environ.setdefault("XDG_RUNTIME_DIR", "/tmp/runtime-root")
os.environ.setdefault("LANG", "zh_CN.UTF-8")
os.environ.setdefault("LC_ALL", "zh_CN.UTF-8")
os.environ.setdefault("LANGUAGE", "zh_CN:zh")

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
    # Forward to ALSA/PulseAudio if present later
    for cmd in (
        ["pactl", "set-sink-volume", "@DEFAULT_SINK@", f"{val}%"],
        ["amixer", "-q", "sset", "Master", f"{val}%"],
    ):
        try:
            subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except OSError:
            pass
    return val


def run_ui():
    import gi
    gi.require_version("Gtk", "3.0")
    gi.require_version("Gdk", "3.0")
    from gi.repository import Gdk, GLib, Gtk

    css = b"""
    window.hud-pill {
        background-color: #080E1B;
        border: 2px solid #34D399;
        border-radius: 0px;
    }
    window.hud-pill.composited {
        background-color: rgba(8, 14, 27, 0.94);
        border: 1px solid rgba(52, 211, 153, 0.65);
        border-radius: 22px;
    }
    window.power-menu {
        background-color: #070C17;
        border: 2px solid #263B59;
        border-radius: 0px;
    }
    window.power-menu.composited {
        background-color: rgba(7, 12, 23, 0.96);
        border: 1px solid rgba(96, 165, 250, 0.45);
        border-radius: 26px;
    }
    window.blackout {
        background-color: #000000;
    }
    label.hud-text {
        color: #F8FAFC;
        font-family: "Noto Sans CJK SC", sans-serif;
        font-size: 16px;
        font-weight: bold;
    }
    label.menu-title {
        color: #F1F5F9;
        font-family: "Noto Sans CJK SC", sans-serif;
        font-size: 16px;
        font-weight: bold;
    }
    label.menu-subtitle {
        color: #64748B;
        font-family: "DejaVu Sans Mono", "Noto Sans CJK SC", sans-serif;
        font-size: 11px;
    }
    separator.menu-sep {
        background-color: #1B2840;
        min-height: 1px;
        margin: 4px 0 6px 0;
    }
    button.menu-btn {
        background: #101A2D;
        color: #F8FAFC;
        border: 1px solid #263854;
        border-radius: 16px;
        padding: 16px 22px;
        font-family: "Noto Sans CJK SC", sans-serif;
        font-size: 15px;
        font-weight: bold;
        box-shadow: none;
        text-shadow: none;
    }
    button.menu-btn:hover,
    button.menu-btn:active {
        background: #15313A;
        border-color: #34D399;
        color: #ECFDF5;
    }
    button.accent-btn {
        background: #0D2629;
        color: #ECFDF5;
        border: 1px solid #34D399;
        border-radius: 16px;
        padding: 16px 22px;
        font-family: "Noto Sans CJK SC", sans-serif;
        font-size: 15px;
        font-weight: bold;
        box-shadow: none;
        text-shadow: none;
    }
    button.accent-btn:hover,
    button.accent-btn:active {
        background: #143B3F;
        border-color: #6EE7B7;
    }
    button.sleep-btn {
        background: #121B33;
        color: #E0F2FE;
        border: 1px solid #3B82F6;
        border-radius: 16px;
        padding: 16px 22px;
        font-family: "Noto Sans CJK SC", sans-serif;
        font-size: 15px;
        font-weight: bold;
        box-shadow: none;
        text-shadow: none;
    }
    button.sleep-btn:hover,
    button.sleep-btn:active {
        background: #1B294B;
        border-color: #60A5FA;
    }
    button.danger-btn {
        background: #2C1119;
        color: #FEE2E2;
        border: 1px solid #F87171;
        border-radius: 16px;
        padding: 16px 22px;
        font-family: "Noto Sans CJK SC", sans-serif;
        font-size: 15px;
        font-weight: bold;
        box-shadow: none;
        text-shadow: none;
    }
    button.danger-btn:hover,
    button.danger-btn:active {
        background: #451A25;
        border-color: #FCA5A5;
    }
    button.cancel-btn {
        background: #0B111E;
        color: #94A3B8;
        border: 1px solid #1E293B;
        border-radius: 16px;
        padding: 14px 20px;
        font-family: "Noto Sans CJK SC", sans-serif;
        font-size: 14px;
        font-weight: bold;
        box-shadow: none;
        text-shadow: none;
    }
    button.cancel-btn:hover,
    button.cancel-btn:active {
        background: #141E30;
        color: #E2E8F0;
    }
    progressbar trough {
        min-height: 10px;
        border-radius: 5px;
        background-color: #1B273C;
    }
    progressbar progress {
        min-height: 10px;
        border-radius: 5px;
        background-image: linear-gradient(90deg, #10B981, #22D3EE);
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
            visual = screen.get_rgba_visual()
            if visual is not None:
                win.set_visual(visual)
                win.set_app_paintable(True)
                win.get_style_context().add_class("composited")

    state = {"toast_timer": None, "blackout": None, "menu": None, "vol": read_volume()}

    # Toast HUD window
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
    tbar.set_size_request(340, 12)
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
        toast.move((sw - max(w, 400)) // 2, 112)
        if state["toast_timer"] is not None:
            GLib.source_remove(state["toast_timer"])
        state["toast_timer"] = GLib.timeout_add(1600, hide_toast)

    def toggle_osk(*_):
        inject_dbus_env()
        subprocess.Popen(["/usr/local/bin/toggle_osk.sh"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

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
        # Use POPUP (X11 override-redirect) so the pure-black layer covers 100% of
        # 1080x2232 ABOVE xfce4-panel top bar, bottom dock, menus, and Onboard keyboard.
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

    def toggle_power_menu():
        if state["blackout"] is not None:
            wake_blackout()
            return
        if state["menu"] is not None:
            close_menu()
            return
        win = Gtk.Window(type=Gtk.WindowType.TOPLEVEL)
        win.get_style_context().add_class("power-menu")
        apply_surface_mode(win)
        win.set_decorated(False)
        win.set_keep_above(True)
        win.set_skip_taskbar_hint(True)
        win.set_position(Gtk.WindowPosition.CENTER)
        win.set_size_request(660, -1)

        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=13)
        box.set_margin_start(30)
        box.set_margin_end(30)
        box.set_margin_top(26)
        box.set_margin_bottom(26)

        title = Gtk.Label(label="魅族 16s Pro · Linux 7.4")
        title.get_style_context().add_class("menu-title")
        subtitle = Gtk.Label(label="SM8150-AC · 原生主线内核")
        subtitle.get_style_context().add_class("menu-subtitle")
        sep = Gtk.Separator(orientation=Gtk.Orientation.HORIZONTAL)
        sep.get_style_context().add_class("menu-sep")
        box.pack_start(title, False, False, 0)
        box.pack_start(subtitle, False, False, 0)
        box.pack_start(sep, False, False, 2)

        def mk_btn(label, cls, cb):
            b = Gtk.Button(label=label)
            b.get_style_context().add_class(cls)
            b.connect("clicked", cb)
            box.pack_start(b, False, False, 0)

        mk_btn("唤起 / 隐藏触控键盘", "accent-btn", lambda *_: (close_menu(), toggle_osk()))
        mk_btn("OLED 纯黑息屏（点按或按电源键唤醒）", "sleep-btn", enter_blackout)
        mk_btn("重启手机 (Reboot)", "menu-btn", lambda *_: subprocess.Popen(["/sbin/reboot"]))
        mk_btn("关机 (Power Off)", "danger-btn", lambda *_: subprocess.Popen(["/sbin/poweroff"]))
        mk_btn("取消", "cancel-btn", close_menu)

        win.add(box)
        win.connect("destroy", lambda *_: state.__setitem__("menu", None))
        win.show_all()
        state["menu"] = win

    def on_key(code):
        if code == KEY_POWER:
            print("[hw-btn] KEY_POWER", flush=True)
            GLib.idle_add(toggle_power_menu)
        elif state["blackout"] is not None:
            # Any volume key while blacked out wakes screen immediately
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
            GLib.idle_add(show_toast, "已切换触控键盘", None)

    def reader():
        devs = {}
        pressed = set()
        chord_fired = False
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
                        if KEY_VOLUMEUP in pressed and KEY_VOLUMEDOWN in pressed:
                            chord_fired = True
                            on_key(-1)
                    elif value == 0:
                        if code in (KEY_VOLUMEUP, KEY_VOLUMEDOWN) and chord_fired:
                            pressed.discard(code)
                            if KEY_VOLUMEUP not in pressed and KEY_VOLUMEDOWN not in pressed:
                                chord_fired = False
                            continue
                        pressed.discard(code)
                        on_key(code)

    t = threading.Thread(target=reader, daemon=True)
    t.start()
    Gtk.main()


if __name__ == "__main__":
    run_ui()
