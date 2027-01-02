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


def _apply_volume_backend(val):
    inject_dbus_env()
    env = os.environ.copy()
    env.setdefault("HOME", "/root")
    env.setdefault("XDG_RUNTIME_DIR", "/tmp/runtime-root")
    for cmd in (
        ["wpctl", "set-volume", "--limit", "1.0", "@DEFAULT_AUDIO_SINK@", f"{val}%"],
        ["pactl", "set-sink-volume", "@DEFAULT_SINK@", f"{val}%"],
        ["amixer", "-q", "sset", "Master", f"{val}%"],
    ):
        try:
            p = subprocess.run(cmd, env=env, stdin=subprocess.DEVNULL,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=1.5)
            if p.returncode == 0:
                return
        except (OSError, subprocess.TimeoutExpired):
            continue


def write_volume(val):
    val = max(0, min(100, val))
    try:
        with open(STATE_FILE, "w") as f:
            f.write(str(val))
    except OSError:
        pass
    threading.Thread(target=_apply_volume_backend, args=(val,), daemon=True).start()
    return val


def _is_mains_online():
    for ps_dir in sorted(glob.glob("/sys/class/power_supply/*")):
        try:
            with open(os.path.join(ps_dir, "type")) as f:
                tp = f.read().strip().lower()
            if tp not in ("usb", "mains"):
                continue
            on_p = os.path.join(ps_dir, "online")
            if os.path.exists(on_p):
                with open(on_p) as f:
                    if f.read().strip() == "1":
                        return True
        except OSError:
            continue
    return False


_BATT_EMA_PCT = None


def read_battery_status():
    """Read real battery % and charging state from power_supply or PM8150B SPMI ADC."""
    global _BATT_EMA_PCT
    mains_online = None
    for base in sorted(glob.glob("/sys/class/power_supply/*")):
        try:
            tp_p = os.path.join(base, "type")
            if not os.path.exists(tp_p):
                continue
            with open(tp_p) as f:
                if f.read().strip().lower() != "battery":
                    continue
            sc_p = os.path.join(base, "scope")
            if os.path.exists(sc_p):
                with open(sc_p) as f:
                    if f.read().strip().lower() == "device":
                        continue
            cap_p = os.path.join(base, "capacity")
            if not os.path.exists(cap_p):
                continue
            with open(cap_p) as f:
                pct = max(0, min(100, int(f.read().strip())))
            st = ""
            st_p = os.path.join(base, "status")
            if os.path.exists(st_p):
                with open(st_p) as f:
                    st = f.read().strip().lower()
            if st == "charging":
                charging = True
            elif st == "full":
                if mains_online is None:
                    mains_online = _is_mains_online()
                charging = mains_online
            else:
                charging = False
            volts = None
            vn_p = os.path.join(base, "voltage_now")
            if os.path.exists(vn_p):
                try:
                    raw_uv = int(open(vn_p).read().strip())
                    if raw_uv > 0:
                        volts = raw_uv / 1e6
                except Exception:
                    pass
            return {"pct": pct, "charging": charging, "volts": volts}
        except Exception:
            continue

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

    if vbat_uv is None or not (2500000 <= vbat_uv <= 4650000):
        return None

    v = vbat_uv / 1000000.0
    charging = bool(usb_uv is not None and usb_uv >= 4000000)
    # Compensate ~45 mV rail rise while USB VBUS is charging so resting OCV % is accurate
    ocv = v - (0.045 if charging else 0.0)
    curve = (
        (3.42, 1),
        (3.55, 5),
        (3.65, 12),
        (3.71, 20),
        (3.76, 32),
        (3.81, 45),
        (3.88, 58),
        (3.97, 72),
        (4.08, 84),
        (4.18, 92),
        (4.30, 100),
    )
    if ocv <= curve[0][0]:
        raw_pct = float(curve[0][1])
    elif ocv >= curve[-1][0]:
        raw_pct = 100.0
    else:
        raw_pct = 50.0
        for i in range(len(curve) - 1):
            v0, p0 = curve[i]
            v1, p1 = curve[i + 1]
            if v0 <= ocv <= v1:
                raw_pct = p0 + (p1 - p0) * ((ocv - v0) / (v1 - v0))
                break

    if _BATT_EMA_PCT is None:
        _BATT_EMA_PCT = raw_pct
    else:
        _BATT_EMA_PCT = _BATT_EMA_PCT * 0.75 + raw_pct * 0.25
    pct = max(1, min(100, int(_BATT_EMA_PCT + 0.5)))
    return {"pct": pct, "charging": charging, "volts": v}


def find_backlight():
    """Return (dir, brightness, max_brightness, bl_power_path) for real hardware backlight, else None."""
    for d in sorted(glob.glob("/sys/class/backlight/*")):
        bp = os.path.join(d, "brightness")
        mp = os.path.join(d, "max_brightness")
        if os.path.exists(bp) and os.path.exists(mp):
            try:
                cur = int(open(bp).read().strip())
                mx = max(1, int(open(mp).read().strip()))
                pp = os.path.join(d, "bl_power")
                return d, cur, mx, (pp if os.path.exists(pp) else None)
            except Exception:
                continue
    return None


def set_backlight_hw(bl_info, brightness=None, bl_power=None):
    if not bl_info:
        return False
    d, _cur, mx, pp = bl_info
    ok = True
    if bl_power is not None and pp:
        try:
            with open(pp, "w") as f:
                f.write(str(int(bl_power)))
        except OSError:
            ok = False
    if brightness is not None:
        val = max(0, min(mx, int(brightness)))
        try:
            with open(os.path.join(d, "brightness"), "w") as f:
                f.write(str(val))
        except OSError:
            ok = False
    return ok


def persist_all_sync():
    if os.path.exists("/usr/local/bin/m1973-persist-save"):
        try:
            subprocess.run(
                ["/usr/local/bin/m1973-persist-save", "all"],
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                timeout=4,
            )
        except Exception:
            pass


def reboot_linux_recovery():
    """Invoke ARM64 SYS_reboot(RESTART2, 'recovery') so qcom-pon writes mode-recovery=<0x1>."""
    import ctypes
    persist_all_sync()
    os.sync()
    libc = ctypes.CDLL(None, use_errno=True)
    LINUX_REBOOT_MAGIC1 = 0xfee1dead
    LINUX_REBOOT_MAGIC2 = 672274793
    LINUX_REBOOT_CMD_RESTART2 = 0xa1b2c3d4
    SYS_reboot_arm64 = 142
    rc = libc.syscall(
        SYS_reboot_arm64,
        ctypes.c_ulong(LINUX_REBOOT_MAGIC1),
        ctypes.c_ulong(LINUX_REBOOT_MAGIC2),
        ctypes.c_uint(LINUX_REBOOT_CMD_RESTART2),
        ctypes.c_char_p(b"recovery\x00"),
    )
    if rc != 0:
        # Fallback if syscall fails (e.g. non-root)
        subprocess.Popen(["sh", "-c", "sync; /sbin/reboot -f || /bin/busybox reboot -f"])


def read_wifi_short_status():
    ifaces = [n for n in os.listdir("/sys/class/net") if n.startswith(("wl", "wlan"))] if os.path.isdir("/sys/class/net") else []
    if not ifaces:
        return "驱动适配中"
    try:
        c_env = dict(os.environ, LC_ALL="C", LANG="C")
        out = subprocess.check_output(
            ["nmcli", "-t", "-f", "ACTIVE,SSID", "dev", "wifi"],
            text=True, stderr=subprocess.DEVNULL, timeout=2, env=c_env,
        )
        for ln in out.splitlines():
            if ln.startswith(("yes:", "是:")):
                ssid = ln.split(":", 1)[1].strip()
                return ssid[:10] if ssid else "已连接"
    except Exception:
        pass
    return "点此连接"


def read_rotation_label():
    try:
        v = open("/run/m1973_rotation").read().strip()
    except OSError:
        v = "normal"
    return {"normal": "当前竖屏", "left": "横屏 (左)", "right": "横屏 (右)", "inverted": "倒置 180°"}.get(v, "当前竖屏")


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

    items = [ram_txt, up_txt]
    bst = read_battery_status()
    if bst is not None:
        tag = "⚡" if bst["charging"] else "电量"
        if bst["volts"] is not None:
            items.append(f"{tag} {bst['pct']}% ({bst['volts']:.2f}V)")
        else:
            items.append(f"{tag} {bst['pct']}%")
    if temp_txt:
        items.append(f"温度 {temp_txt}")
    return items


def run_ui():
    import signal
    # Ignore SIGUSR1 during GTK/Cairo import so an early Dock tap never terminates the daemon
    signal.signal(signal.SIGUSR1, signal.SIG_IGN)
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
        font-size: 32px;
        font-weight: 600;
    }
    label.sheet-brand {
        color: #ECEBE6;
        font-family: "Noto Sans CJK SC", sans-serif;
        font-size: 40px;
        font-weight: 600;
        letter-spacing: 0.8px;
    }
    label.sheet-meta {
        color: #787772;
        font-family: "Noto Sans CJK SC", sans-serif;
        font-size: 20px;
        letter-spacing: 1.4px;
    }
    label.chip {
        background-color: #151518;
        border: 1px solid #232327;
        border-radius: 14px;
        color: #B4B3AE;
        font-family: "Noto Sans CJK SC", sans-serif;
        font-size: 22px;
        padding: 8px 16px;
    }
    label.tile-title {
        color: #ECEBE6;
        font-family: "Noto Sans CJK SC", sans-serif;
        font-size: 31px;
        font-weight: 600;
    }
    label.tile-sub {
        color: #84837E;
        font-family: "Noto Sans CJK SC", sans-serif;
        font-size: 21px;
    }
    button.tile {
        background-color: #141417;
        background-image: none;
        border: 1px solid #232327;
        border-radius: 22px;
        padding: 24px 16px 22px 16px;
        box-shadow: none;
        text-shadow: none;
    }
    button.tile:hover, button.tile:active {
        background-color: #1F1F24;
        border-color: #3A3A42;
    }
    button.tile-power {
        background-color: #1A1110;
        border-color: #46231D;
        color: #ECEBE6;
        font-family: "Noto Sans CJK SC", sans-serif;
        font-size: 29px;
        font-weight: 600;
        border-radius: 20px;
        padding: 20px 22px;
        box-shadow: none;
        text-shadow: none;
    }
    button.tile-power:hover, button.tile-power:active {
        background-color: #2A1613;
        border-color: #C84B31;
    }
    scale.bl-scale trough {
        min-height: 14px;
        border-radius: 7px;
        background-color: #1E1E24;
    }
    scale.bl-scale highlight {
        min-height: 14px;
        border-radius: 7px;
        background-color: #ECEBE6;
    }
    scale.bl-scale slider {
        min-width: 34px;
        min-height: 34px;
        border-radius: 17px;
        background-image: none;
        background-color: #ECEBE6;
        border: 1px solid #3A3A44;
    }
    label.bl-cap {
        color: #8E8D88;
        font-family: "Noto Sans CJK SC", sans-serif;
        font-size: 21px;
    }
    button.bar-btn {
        background-color: #141417;
        background-image: none;
        border: 1px solid #232327;
        border-radius: 20px;
        color: #ECEBE6;
        font-family: "Noto Sans CJK SC", sans-serif;
        font-size: 29px;
        font-weight: 600;
        padding: 22px 24px;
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
        border-radius: 20px;
        color: #8C8B86;
        font-family: "Noto Sans CJK SC", sans-serif;
        font-size: 29px;
        font-weight: 600;
        padding: 20px 24px;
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
        da.set_size_request(78, 78)

        def on_draw(_w, cr):
            cr.set_antialias(cairo.ANTIALIAS_BEST)
            cx, cy = 39.0, 39.0
            # Soft tinted circular medallion
            cr.set_source_rgba(*bg_rgb, 0.95)
            cr.arc(cx, cy, 33.5, 0, 2 * math.pi)
            cr.fill()
            cr.set_source_rgba(*color_rgb, 0.14)
            cr.set_line_width(2.2)
            cr.arc(cx, cy, 33.5, 0, 2 * math.pi)
            cr.stroke()

            cr.set_source_rgba(*color_rgb, 1.0)
            cr.set_line_width(2.7)
            cr.set_line_cap(cairo.LINE_CAP_ROUND)
            cr.set_line_join(cairo.LINE_JOIN_ROUND)

            if kind == "osk":
                # Clean rounded keyboard outline + key dots
                x0, y0, w, h, r = cx - 16.5, cy - 11.0, 33.0, 22.0, 4.2
                cr.new_sub_path()
                cr.arc(x0 + w - r, y0 + r, r, -math.pi / 2, 0)
                cr.arc(x0 + w - r, y0 + h - r, r, 0, math.pi / 2)
                cr.arc(x0 + r, y0 + h - r, r, math.pi / 2, math.pi)
                cr.arc(x0 + r, y0 + r, r, math.pi, 3 * math.pi / 2)
                cr.close_path()
                cr.stroke()
                for kx in (-9.6, -3.4, 3.4, 9.6):
                    cr.move_to(cx + kx, cy - 3.4)
                    cr.line_to(cx + kx, cy - 3.4)
                cr.stroke()
                cr.move_to(cx - 9.0, cy + 4.2)
                cr.line_to(cx + 9.0, cy + 4.2)
                cr.stroke()
            elif kind == "sleep":
                # Crisp crescent moon
                cr.arc(cx + 2.0, cy, 13.2, math.radians(52), math.radians(312))
                cr.arc_negative(cx + 8.0, cy - 3.0, 10.5, math.radians(280), math.radians(82))
                cr.close_path()
                cr.stroke()
            elif kind == "wifi":
                for rad in (15.5, 9.8, 4.2):
                    cr.new_sub_path()
                    cr.arc(cx, cy + 9.0, rad, math.radians(225), math.radians(315))
                    cr.stroke()
                cr.arc(cx, cy + 9.5, 1.8, 0, 2 * math.pi)
                cr.fill()
            elif kind == "rotate":
                x0, y0, w, h, r = cx - 10.0, cy - 13.0, 16.0, 24.0, 3.0
                cr.new_sub_path()
                cr.arc(x0 + w - r, y0 + r, r, -math.pi / 2, 0)
                cr.arc(x0 + w - r, y0 + h - r, r, 0, math.pi / 2)
                cr.arc(x0 + r, y0 + h - r, r, math.pi / 2, math.pi)
                cr.arc(x0 + r, y0 + r, r, math.pi, 3 * math.pi / 2)
                cr.close_path()
                cr.stroke()
                cr.arc(cx + 4.0, cy + 1.0, 14.0, math.radians(-30), math.radians(65))
                cr.stroke()
            elif kind == "reboot_linux":
                # Clean circular reload arrow + subtle inner center dot (stay in Linux)
                cr.arc(cx, cy, 13.2, math.radians(-55), math.radians(235))
                cr.stroke()
                ax = cx + 13.2 * math.cos(math.radians(-55))
                ay = cy + 13.2 * math.sin(math.radians(-55))
                cr.move_to(ax - 7.2, ay - 1.1)
                cr.line_to(ax + 0.7, ay + 1.4)
                cr.line_to(ax - 1.1, ay - 6.6)
                cr.stroke()
                cr.arc(cx, cy, 2.8, 0, 2 * math.pi)
                cr.fill()
            elif kind == "reboot":
                # Clean horizontal return/switch arrow (switch back to Flyme)
                cr.move_to(cx - 13.0, cy - 5.5)
                cr.line_to(cx + 12.0, cy - 5.5)
                cr.line_to(cx + 5.5, cy - 11.8)
                cr.stroke()
                cr.move_to(cx + 13.0, cy + 5.5)
                cr.line_to(cx - 12.0, cy + 5.5)
                cr.line_to(cx - 5.5, cy + 11.8)
                cr.stroke()
                # Circular arrow
                cr.arc(cx, cy, 13.2, math.radians(-55), math.radians(235))
                cr.stroke()
                ax = cx + 13.2 * math.cos(math.radians(-55))
                ay = cy + 13.2 * math.sin(math.radians(-55))
                cr.move_to(ax - 7.2, ay - 1.1)
                cr.line_to(ax + 0.7, ay + 1.4)
                cr.line_to(ax - 1.1, ay - 6.6)
                cr.stroke()
            elif kind == "power":
                # Classic hardware power glyph
                cr.arc(cx, cy + 1.4, 13.2, math.radians(-52), math.radians(232))
                cr.stroke()
                cr.move_to(cx, cy - 15.2)
                cr.line_to(cx, cy - 0.7)
                cr.stroke()
            return False

        da.connect("draw", on_draw)
        return da

    state = {
        "toast_timer": None,
        "blackout": None,
        "blackout_at": 0.0,
        "saved_bl": None,
        "hw_sleep": False,
        "menu": None,
        "vol": read_volume(),
    }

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
    tbar.set_size_request(380, 12)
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
        toast.move((sw - max(w, 460)) // 2, 118)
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
            if state.get("hw_sleep"):
                bl = find_backlight()
                try:
                    subprocess.call(["xset", "dpms", "force", "on"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                except OSError:
                    pass
                try:
                    with open("/sys/class/graphics/fb0/blank", "w") as f:
                        f.write("0")
                except OSError:
                    pass
                if bl is not None:
                    restore_val = state.get("saved_bl")
                    if restore_val is None or restore_val < max(64, bl[2] // 10):
                        restore_val = max(128, bl[2] // 2)
                    set_backlight_hw(bl, brightness=restore_val, bl_power=0)
                state["hw_sleep"] = False
                state["saved_bl"] = None
                time.sleep(0.06)
            state["blackout"].destroy()
            state["blackout"] = None

    def enter_blackout(*_):
        close_menu()
        toast.hide()
        if state["blackout"] is not None:
            wake_blackout()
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

        # Real hardware screen-off when /sys/class/backlight/* exists (system stays 100% alive!)
        bl = find_backlight()
        if bl is not None:
            state["saved_bl"] = bl[1] if bl[1] > 0 else max(128, bl[2] // 2)
            state["hw_sleep"] = True
            set_backlight_hw(bl, brightness=0, bl_power=4)
            try:
                with open("/sys/class/graphics/fb0/blank", "w") as f:
                    f.write("4")
            except OSError:
                pass
            try:
                subprocess.Popen(["xset", "dpms", "force", "off"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            except OSError:
                pass
            print("[hw-btn] TRUE hardware screen-off (bl_power=4 + fb0/blank=4; system active)", flush=True)
        else:
            state["hw_sleep"] = False
            print("[hw-btn] OLED #000000 blackout fallback (no /sys/class/backlight yet)", flush=True)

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
        sw = screen.get_width() if screen is not None else 1080
        sh = screen.get_height() if screen is not None else 2232
        is_land = sw > sh
        win.set_size_request(min(sw - 120, 1180) if is_land else 960, -1)

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=14 if is_land else 16)
        root.set_margin_start(32)
        root.set_margin_end(32)
        root.set_margin_top(24 if is_land else 30)
        root.set_margin_bottom(24 if is_land else 28)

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

        # Real hardware brightness slider (only shown live when /sys/class/backlight/* exists)
        bl_info = find_backlight()
        if bl_info is not None:
            bl_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=14)
            bl_lbl = Gtk.Label(label="亮度")
            bl_lbl.get_style_context().add_class("bl-cap")
            bl_scale = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, 1, 100, 1)
            bl_scale.get_style_context().add_class("bl-scale")
            bl_scale.set_draw_value(False)
            bl_scale.set_hexpand(True)
            bl_scale.set_value(max(1, min(100, int(round(bl_info[1] * 100.0 / bl_info[2])))))

            def on_bl_change(_w, info=bl_info):
                val = max(1, min(info[2], int(round(bl_scale.get_value() * info[2] / 100.0))))
                set_backlight_hw(info, brightness=val, bl_power=0)

            bl_scale.connect("value-changed", on_bl_change)
            bl_row.pack_start(bl_lbl, False, False, 0)
            bl_row.pack_start(bl_scale, True, True, 0)
            root.pack_start(bl_row, False, False, 0)
        else:
            bl_hint = Gtk.Label(label="亮度调节需加载 msm_drm + sofef00m 面板驱动")
            bl_hint.get_style_context().add_class("bl-cap")
            bl_hint.set_halign(Gtk.Align.CENTER)
            root.pack_start(bl_hint, False, False, 0)

        sep = Gtk.Separator(orientation=Gtk.Orientation.HORIZONTAL)
        sep.get_style_context().add_class("sheet-sep")
        root.pack_start(sep, False, False, 0)

        # Flyme-inspired OLED 3x2 (or 2x3 portrait) Control Grid
        grid = Gtk.Grid()
        grid.set_row_spacing(12)
        grid.set_column_spacing(12)
        grid.set_column_homogeneous(True)
        grid.set_row_homogeneous(True)

        FG_INK = (0.925, 0.922, 0.902)   # #ECEBE6 warm off-white
        BG_MED = (0.114, 0.114, 0.129)   # #1D1D21 matte graphite

        sleep_title = "硬件息屏" if bl_info is not None else "纯黑息屏"
        sleep_sub = "关闭面板·后台活跃" if bl_info is not None else "点按或按键唤醒"

        t_sleep = make_tile(
            "sleep", FG_INK, BG_MED,
            sleep_title, sleep_sub, "tile-sleep",
            enter_blackout,
        )
        t_wifi = make_tile(
            "wifi", FG_INK, BG_MED,
            "Wi-Fi", read_wifi_short_status(), "tile-wifi",
            lambda *_: (close_menu(), subprocess.Popen(["/usr/local/bin/wifi_settings.sh"])),
        )
        t_rot = make_tile(
            "rotate", FG_INK, BG_MED,
            "显示与旋转", read_rotation_label(), "tile-rotate",
            lambda *_: (close_menu(), subprocess.Popen(["/usr/local/bin/m1973-display.py"])),
        )
        t_osk = make_tile(
            "osk", FG_INK, BG_MED,
            "触控键盘", "唤起 / 隐藏", "tile-osk",
            lambda *_: (close_menu(), toggle_osk()),
        )

        def do_reboot_linux(*_):
            close_menu()
            threading.Thread(target=reboot_linux_recovery, daemon=True).start()

        def do_reboot_flyme(*_):
            close_menu()
            def _go():
                persist_all_sync()
                subprocess.Popen(["sh", "-c", "sync; /sbin/reboot -f || /bin/busybox reboot -f || echo b > /proc/sysrq-trigger"])
            threading.Thread(target=_go, daemon=True).start()

        def do_poweroff(*_):
            close_menu()
            def _go():
                persist_all_sync()
                subprocess.Popen(["sh", "-c", "sync; /sbin/poweroff -f || /bin/busybox poweroff -f || echo o > /proc/sysrq-trigger"])
            threading.Thread(target=_go, daemon=True).start()

        t_reboot_linux = make_tile(
            "reboot_linux", FG_INK, BG_MED,
            "重启 Linux", "经 recovery 模式", "tile-reboot-linux",
            do_reboot_linux,
        )
        t_reboot_flyme = make_tile(
            "reboot", FG_INK, BG_MED,
            "重启 Flyme", "返回安卓系统", "tile-reboot",
            do_reboot_flyme,
        )

        tiles = [t_sleep, t_wifi, t_rot, t_osk, t_reboot_linux, t_reboot_flyme]
        cols = 3 if is_land else 2
        for idx, tile in enumerate(tiles):
            grid.attach(tile, idx % cols, idx // cols, 1, 1)
        root.pack_start(grid, False, False, 2)

        # Bottom action row: Close active window | Power Off (vermilion accent ONLY here!)
        act_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        act_row.set_homogeneous(True)
        b_close = Gtk.Button(label="关闭当前窗口")
        b_close.get_style_context().add_class("bar-btn")
        b_close.connect("clicked", close_active_win)
        b_power = Gtk.Button(label="关机")
        b_power.get_style_context().add_class("tile-power")
        b_power.connect("clicked", do_poweroff)
        act_row.pack_start(b_close, True, True, 0)
        act_row.pack_start(b_power, True, True, 0)
        root.pack_start(act_row, False, False, 0)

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

    # Live top-right status bar battery indicator (Cairo battery tray glyph + %% next to clock)
    batt_tray = {"icon": None, "last_sig": None, "last_fmt": None}
    try:
        si = Gtk.StatusIcon()
        si.set_title("m1973-battery")
        si.connect("activate", lambda *_: toggle_power_menu())
        batt_tray["icon"] = si
    except Exception:
        pass

    def draw_battery_pixbuf(pct, charging):
        # 48x48 OLED canvas; libsystray scales to 38px centered inside the 96px top bar.
        # Shift vertical center down slightly so battery icon shares optical center y=51.5 with #clock-button!
        sz = 48
        surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, sz, sz)
        cr = cairo.Context(surf)
        cr.set_antialias(cairo.ANTIALIAS_BEST)
        cr.set_source_rgb(0.0, 0.0, 0.0)
        cr.paint()

        low = pct <= 15 and not charging
        rim_col = (0.784, 0.294, 0.192) if low else (0.925, 0.922, 0.902)
        fill_col = (0.498, 0.659, 0.525) if charging else rim_col

        bx, by, bw, bh, br = 3.0, 15.0, 38.0, 27.0, 5.2
        cr.new_sub_path()
        cr.arc(bx + bw - br, by + br, br, -math.pi / 2, 0)
        cr.arc(bx + bw - br, by + bh - br, br, 0, math.pi / 2)
        cr.arc(bx + br, by + bh - br, br, math.pi / 2, math.pi)
        cr.arc(bx + br, by + br, br, math.pi, 3 * math.pi / 2)
        cr.close_path()
        cr.set_source_rgb(*rim_col)
        cr.set_line_width(3.0)
        cr.stroke()

        # Positive terminal nub
        cr.set_source_rgb(*rim_col)
        cr.rectangle(43.0, 22.5, 3.6, 12.0)
        cr.fill()

        # Proportional inner charge bar
        fw = max(3.0, 29.0 * (pct / 100.0))
        cr.set_source_rgb(*fill_col)
        cr.rectangle(7.5, 19.5, fw, 18.0)
        cr.fill()

        if charging:
            # Crisp high-contrast charging bolt centered on (22.0, 28.5)
            cr.set_source_rgb(0.0, 0.0, 0.0)
            cr.set_line_width(4.6)
            cr.set_line_join(cairo.LINE_JOIN_ROUND)
            cr.move_to(24.2, 17.5)
            cr.line_to(17.8, 28.8)
            cr.line_to(23.8, 28.8)
            cr.line_to(19.8, 39.5)
            cr.stroke_preserve()
            cr.set_source_rgb(1.0, 1.0, 1.0)
            cr.set_line_width(2.2)
            cr.stroke()

        return Gdk.pixbuf_get_from_surface(surf, 0, 0, sz, sz)

    def update_top_battery():
        bst = read_battery_status()
        if bst is None:
            return True
        pct = bst["pct"]
        chg = bst["charging"]
        sig = (pct // 2, chg)
        if batt_tray["icon"] is not None and batt_tray["last_sig"] != sig:
            try:
                pb = draw_battery_pixbuf(pct, chg)
                if pb is not None:
                    batt_tray["icon"].set_from_pixbuf(pb)
                    batt_tray["icon"].set_visible(True)
                    batt_tray["last_sig"] = sig
            except Exception:
                pass
        fmt = f"{pct}%%  %H:%M"
        inject_dbus_env()
        cur_fmt = ""
        try:
            cur_fmt = subprocess.check_output(
                ["xfconf-query", "-c", "xfce4-panel", "-p", "/plugins/plugin-8/digital-time-format"],
                text=True, stderr=subprocess.DEVNULL,
            ).strip()
        except Exception:
            pass
        if batt_tray["last_fmt"] != fmt or cur_fmt != fmt:
            try:
                rc = subprocess.call(
                    ["xfconf-query", "-c", "xfce4-panel", "-p", "/plugins/plugin-8/digital-time-format", "-s", fmt],
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                )
                if rc == 0:
                    batt_tray["last_fmt"] = fmt
            except Exception:
                pass
        return True

    GLib.timeout_add(800, lambda: (update_top_battery(), False)[1])
    GLib.timeout_add_seconds(20, update_top_battery)

    # Unified OLED top-right Wi-Fi & Bluetooth status icons (replace nm-applet & blueman-tray!)
    # Single-tap opens our exact Flyme-style wifi_settings.sh / bt_settings.sh panels.
    wifi_tray = {"icon": None, "last_sig": None}
    bt_tray = {"icon": None, "last_sig": None}
    try:
        wi = Gtk.StatusIcon()
        wi.set_title("m1973-wifi-tray")
        wi.set_tooltip_text("Wi-Fi 网络设置")
        wi.connect("activate", lambda *_: subprocess.Popen(["/usr/local/bin/wifi_settings.sh"], stdin=subprocess.DEVNULL))
        wifi_tray["icon"] = wi
    except Exception:
        pass
    try:
        bi = Gtk.StatusIcon()
        bi.set_title("m1973-bt-tray")
        bi.set_tooltip_text("蓝牙设备")
        bi.connect("activate", lambda *_: subprocess.Popen(["/usr/local/bin/bt_settings.sh"], stdin=subprocess.DEVNULL))
        bt_tray["icon"] = bi
    except Exception:
        pass

    def draw_wifi_pixbuf(st, level):
        sz = 48
        surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, sz, sz)
        cr = cairo.Context(surf)
        cr.set_antialias(cairo.ANTIALIAS_BEST)
        cr.set_source_rgb(0.0, 0.0, 0.0)
        cr.paint()
        cx, cy = 24.0, 39.0
        cr.set_line_width(3.4)
        cr.set_line_cap(cairo.LINE_CAP_ROUND)
        on_col = (0.925, 0.922, 0.902)
        dim_col = (0.50, 0.495, 0.475)
        off_col = (0.25, 0.25, 0.28)
        for idx, rad in enumerate((9.2, 16.0, 22.8)):
            if st == "connected":
                col = on_col if level > idx else off_col
            elif st == "disconnected":
                col = dim_col
            else:
                col = off_col
            cr.set_source_rgb(*col)
            cr.new_sub_path()
            cr.arc(cx, cy, rad, math.radians(225), math.radians(315))
            cr.stroke()
        cr.set_source_rgb(*(on_col if st == "connected" else (dim_col if st == "disconnected" else off_col)))
        cr.arc(cx, cy - 1.5, 2.5, 0, 2 * math.pi)
        cr.fill()
        if st == "disconnected":
            # Subtle diagonal slash (clean monochrome, never a scary desktop red-X computer icon!)
            cr.set_source_rgb(0.0, 0.0, 0.0)
            cr.set_line_width(5.6)
            cr.move_to(11.0, 38.0); cr.line_to(37.0, 14.0); cr.stroke()
            cr.set_source_rgb(0.784, 0.294, 0.192)
            cr.set_line_width(2.4)
            cr.move_to(11.0, 38.0); cr.line_to(37.0, 14.0); cr.stroke()
        return Gdk.pixbuf_get_from_surface(surf, 0, 0, sz, sz)

    def draw_bt_pixbuf(st):
        sz = 48
        surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, sz, sz)
        cr = cairo.Context(surf)
        cr.set_antialias(cairo.ANTIALIAS_BEST)
        cr.set_source_rgb(0.0, 0.0, 0.0)
        cr.paint()
        if st == "connected":
            col = (0.482, 0.584, 0.698)
        elif st == "off":
            col = (0.40, 0.395, 0.385)
        else:
            col = (0.925, 0.922, 0.902)
        cr.set_source_rgb(*col)
        cr.set_line_width(3.0)
        cr.set_line_cap(cairo.LINE_CAP_ROUND)
        cr.set_line_join(cairo.LINE_JOIN_ROUND)
        # Optical center aligned at y=28.5 to match battery icon!
        cx, cy = 24.0, 28.5
        cr.move_to(cx - 7.5, cy - 6.0)
        cr.line_to(cx + 7.5, cy + 6.5)
        cr.line_to(cx, cy + 12.5)
        cr.line_to(cx, cy - 12.5)
        cr.line_to(cx + 7.5, cy - 6.5)
        cr.line_to(cx - 7.5, cy + 6.0)
        cr.stroke()
        return Gdk.pixbuf_get_from_surface(surf, 0, 0, sz, sz)

    def apply_wireless_tray(wst, wlvl, bst):
        if wifi_tray["icon"] is not None:
            sig = (wst, wlvl)
            if wifi_tray["last_sig"] != sig:
                pb = draw_wifi_pixbuf(wst, wlvl)
                if pb is not None:
                    wifi_tray["icon"].set_from_pixbuf(pb)
                    wifi_tray["icon"].set_visible(wst != "absent")
                    wifi_tray["last_sig"] = sig
        if bt_tray["icon"] is not None:
            if bt_tray["last_sig"] != bst:
                if bst == "absent":
                    bt_tray["icon"].set_visible(False)
                else:
                    pb = draw_bt_pixbuf(bst)
                    if pb is not None:
                        bt_tray["icon"].set_from_pixbuf(pb)
                        bt_tray["icon"].set_visible(True)
                bt_tray["last_sig"] = bst
        return False

    def poll_wireless_worker():
        c_env = dict(os.environ, LC_ALL="C", LANG="C")
        while True:
            wst, wlvl = "absent", 0
            try:
                ifaces = [n for n in os.listdir("/sys/class/net") if n.startswith(("wl", "wlan"))]
                if ifaces:
                    p = subprocess.run(["nmcli", "radio", "wifi"], stdin=subprocess.DEVNULL,
                                       capture_output=True, text=True, timeout=3, env=c_env)
                    rtxt = (p.stdout or "").strip().lower()
                    if p.returncode == 0 and ("enabled" in rtxt or "已启用" in rtxt):
                        wst = "disconnected"
                        pw = subprocess.run(["nmcli", "-t", "-f", "ACTIVE,SIGNAL", "dev", "wifi"],
                                            stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=4, env=c_env)
                        if pw.returncode == 0:
                            for ln in (pw.stdout or "").splitlines():
                                if ln.startswith(("yes:", "是:")):
                                    try:
                                        s = int(ln.split(":", 1)[1].strip())
                                    except ValueError:
                                        s = 75
                                    wst = "connected"
                                    wlvl = 3 if s >= 70 else (2 if s >= 40 else 1)
                                    break
                    else:
                        wst = "off"
            except Exception:
                pass
            bst = "absent"
            try:
                pb = subprocess.run(["bluetoothctl", "list"], stdin=subprocess.DEVNULL,
                                    capture_output=True, text=True, timeout=3)
                if pb.returncode == 0 and any(ln.startswith("Controller ") for ln in (pb.stdout or "").splitlines()):
                    ps = subprocess.run(["bluetoothctl", "show"], stdin=subprocess.DEVNULL,
                                        capture_output=True, text=True, timeout=3)
                    if ps.returncode == 0 and "Powered: yes" in (ps.stdout or ""):
                        pc = subprocess.run(["bluetoothctl", "devices", "Connected"], stdin=subprocess.DEVNULL,
                                            capture_output=True, text=True, timeout=3)
                        if pc.returncode == 0 and any(ln.startswith("Device ") for ln in (pc.stdout or "").splitlines()):
                            bst = "connected"
                        else:
                            bst = "on"
                    else:
                        bst = "off"
            except Exception:
                pass
            GLib.idle_add(apply_wireless_tray, wst, wlvl, bst)
            time.sleep(5.0)

    threading.Thread(target=poll_wireless_worker, daemon=True).start()

    # Allow Dock power button to open the same sleek 2x2 OLED Control Sheet via SIGUSR1
    import signal
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGUSR1, lambda *_: (toggle_power_menu(), True)[1])

    t = threading.Thread(target=reader, daemon=True)
    t.start()
    Gtk.main()


if __name__ == "__main__":
    run_ui()
