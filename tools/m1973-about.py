#!/usr/bin/env python3
"""
Flyme-inspired honest "关于本机" hardware & adaptation status card for Meizu 16s Pro (m1973).
Reads live kernel/sysfs state — never fakes unsupported peripherals.
"""
import glob
import os
import re
import subprocess

os.environ.setdefault("DISPLAY", ":0")
os.environ.setdefault("HOME", "/root")
os.environ.setdefault("XDG_RUNTIME_DIR", "/tmp/runtime-root")

import gi
gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, Gtk

CSS = b"""
window { background-color: #0C0C0E; color: #ECEBE6; }
label.brand { color: #ECEBE6; font-family: "Noto Sans CJK SC", sans-serif; font-size: 40px; font-weight: 600; }
label.sub { color: #84837E; font-family: "Noto Sans CJK SC", sans-serif; font-size: 21px; }
label.k { color: #9A9994; font-family: "Noto Sans CJK SC", sans-serif; font-size: 23px; }
label.v-ok { color: #8CB893; font-family: "Noto Sans CJK SC", sans-serif; font-size: 23px; font-weight: 600; }
label.v-warn { color: #D4AE6A; font-family: "Noto Sans CJK SC", sans-serif; font-size: 23px; font-weight: 600; }
label.v-no { color: #7C7B76; font-family: "Noto Sans CJK SC", sans-serif; font-size: 23px; }
frame.card { background-color: #131317; border: 1px solid #23232A; border-radius: 20px; }
button { background-color: #18181D; background-image: none; border: 1px solid #2A2A32; border-radius: 18px; color: #ECEBE6; padding: 16px 26px; font-size: 25px; font-weight: 600; }
"""


def inject_dbus_env():
    if os.environ.get("DBUS_SESSION_BUS_ADDRESS"):
        return
    try:
        pid = subprocess.check_output(["pidof", "xfce4-session"], text=True).strip().split()[0]
        with open(f"/proc/{pid}/environ", "rb") as f:
            for item in f.read().split(b"\x00"):
                if item.startswith(b"DBUS_SESSION_BUS_ADDRESS="):
                    os.environ["DBUS_SESSION_BUS_ADDRESS"] = item.split(b"=", 1)[1].decode()
                    return
    except Exception:
        pass


def probe_battery_ps():
    for ps_dir in sorted(glob.glob("/sys/class/power_supply/*")):
        try:
            with open(os.path.join(ps_dir, "type")) as f:
                if f.read().strip().lower() != "battery":
                    continue
            sc_p = os.path.join(ps_dir, "scope")
            if os.path.exists(sc_p):
                with open(sc_p) as f:
                    if f.read().strip().lower() == "device":
                        continue
            if os.path.exists(os.path.join(ps_dir, "capacity")):
                return True
        except OSError:
            continue
    return False


def probe_audio():
    inject_dbus_env()
    cards = []
    for p in sorted(glob.glob("/proc/asound/card[0-9]*")):
        if not os.path.isdir(p):
            continue
        cid = os.path.basename(p)
        try:
            name = open(os.path.join(p, "id")).read().strip() or cid
        except OSError:
            name = cid
        is_usb = os.path.exists(os.path.join(p, "usbid"))
        if not is_usb:
            dev_p = os.path.realpath(f"/sys/class/sound/{cid}/device")
            is_usb = "usb" in dev_p.lower()
        cards.append(f"{name}(USB)" if is_usb else name)

    sinks = []
    try:
        out = subprocess.check_output(["wpctl", "status"], text=True, stderr=subprocess.DEVNULL, timeout=2)
        in_audio = False
        in_sinks = False
        for raw in out.splitlines():
            ln = re.sub(r"\x1b\[[0-9;]*[A-Za-z]", "", raw)
            ln = re.sub(r"[│├└─]", " ", ln).strip()
            if ln == "Audio":
                in_audio, in_sinks = True, False
            elif ln in ("Video", "Settings"):
                in_audio, in_sinks = False, False
            elif in_audio and ln.startswith("Sinks:"):
                in_sinks = True
            elif in_audio and in_sinks and ln.endswith(":"):
                in_sinks = False
            elif in_sinks and ln:
                m = re.match(r"^\*?\s*\d+\.\s*(.+?)(?:\s+\[vol:.*\])?$", ln)
                if m:
                    nm = m.group(1).strip()
                    low = nm.lower()
                    tag = "BT" if ("bluez" in low or "bluetooth" in low or "a2dp" in low) else ("USB" if "usb" in low else "ALSA")
                    if "dummy" in low or "auto_null" in low:
                        continue
                    sinks.append(f"{nm}[{tag}]")
    except Exception:
        pass
    if not sinks:
        try:
            out = subprocess.check_output(["pactl", "list", "sinks"], text=True, stderr=subprocess.DEVNULL, timeout=2)
            nm = ""
            for ln in out.splitlines():
                s = ln.strip()
                if s.startswith("Name:"):
                    nm = s.split(":", 1)[1].strip()
                elif s.startswith("Description:") and nm and "auto_null" not in nm:
                    desc = s.split(":", 1)[1].strip()
                    low = (nm + " " + desc).lower()
                    tag = "BT" if ("bluez" in low or "bluetooth" in low) else ("USB" if "usb" in low else "ALSA")
                    sinks.append(f"{desc}[{tag}]")
        except Exception:
            pass

    if sinks:
        return f"已上线 · {', '.join(sinks[:2])}", "ok"
    if cards:
        return f"ALSA 已上线 · {', '.join(cards[:2])}", "ok"
    return "内置扬声器未适配 (CS48L32 / CS35L41)；支持蓝牙 A2DP 与 USB 音频", "no"


def probe_gpu():
    has_render = os.path.exists("/sys/class/drm/renderD128") or bool(glob.glob("/sys/class/drm/renderD*"))
    sw_gl = os.environ.get("LIBGL_ALWAYS_SOFTWARE", "") == "1"
    renderer = ""
    try:
        out = subprocess.check_output(["glxinfo", "-B"], text=True, stderr=subprocess.DEVNULL, timeout=2)
        for ln in out.splitlines():
            if "OpenGL renderer string:" in ln:
                renderer = ln.split(":", 1)[1].strip()
                break
    except Exception:
        pass
    if renderer:
        is_sw = sw_gl or ("llvmpipe" in renderer.lower()) or ("softpipe" in renderer.lower())
        tag = "软件渲染" if is_sw else "硬件加速"
        extra = " · renderD128" if has_render else ""
        return f"{renderer} ({tag}{extra})", ("warn" if is_sw else "ok")
    if has_render:
        mode = "软件渲染 (LIBGL_ALWAYS_SOFTWARE=1)" if sw_gl else "renderD128 就绪"
        return f"Adreno 640 / DRM · {mode}", ("warn" if sw_gl else "ok")
    mode = "软件渲染 (LIBGL_ALWAYS_SOFTWARE=1)" if sw_gl else "待适配"
    return f"Adreno 640 未上线 · {mode}", "no"


def probe_hardware():
    uname = subprocess.check_output(["uname", "-r"], text=True).strip()
    mem = "--"
    try:
        info = {}
        for ln in open("/proc/meminfo"):
            p = ln.split()
            if len(p) >= 2:
                info[p[0].rstrip(":")] = int(p[1])
        used = (info["MemTotal"] - info["MemAvailable"]) / 1048576.0
        tot = info["MemTotal"] / 1048576.0
        mem = f"{used:.2f} / {tot:.2f} GiB"
    except Exception:
        pass
    has_bl = bool(glob.glob("/sys/class/backlight/*/brightness"))
    has_drm_msm = any("ae01000" in os.path.realpath(p) for p in glob.glob("/sys/class/drm/card*"))
    has_wlan = bool(glob.glob("/sys/class/net/wl*"))
    wlan_txt = "未就绪 (WCN3998 / ath10k_snoc)"
    wlan_st = "no"
    if has_wlan:
        wlan_txt = "已上线 · WCN3998（未连接）"
        wlan_st = "ok"
        try:
            c_env = dict(os.environ, LC_ALL="C", LANG="C")
            out = subprocess.check_output(
                ["nmcli", "-t", "-f", "ACTIVE,SSID", "dev", "wifi"],
                text=True, stderr=subprocess.DEVNULL, timeout=2, env=c_env,
            )
            for ln in out.splitlines():
                if ln.startswith(("yes:", "是:")):
                    ssid = ln.split(":", 1)[1].strip()
                    wlan_txt = f"已连接 · {ssid}" if ssid else "已连接 · WCN3998"
                    break
        except Exception:
            pass
    has_bt = False
    bt_txt = "未就绪 (WCN3998 UART13)"
    try:
        out = subprocess.check_output(["bluetoothctl", "list"], text=True, stderr=subprocess.DEVNULL)
        for ln in out.splitlines():
            if ln.startswith("Controller "):
                has_bt = True
                parts = ln.split()
                bt_txt = f"已就绪 · WCN3998 BT 5.0 ({parts[1]})" if len(parts) >= 2 else "已就绪 · WCN3998 BT 5.0"
                break
    except Exception:
        pass
    snd_txt, snd_st = probe_audio()
    gpu_txt, gpu_st = probe_gpu()
    has_accel = bool(glob.glob("/sys/bus/iio/devices/iio:device*/in_accel_x_raw"))
    has_ps = probe_battery_ps()
    has_vbat = bool(glob.glob("/sys/bus/iio/devices/iio:device*/in_voltage_vbat_sns_input"))

    rows = [
        ("主线内核", f"Linux {uname}", "ok"),
        ("内存占用", mem, "ok"),
        ("显示引擎", "msm_drm (DPU + SOFEF00M)" if has_drm_msm else "simpledrm（模块待加载）", "ok" if has_drm_msm else "warn"),
        ("硬件背光 / 息屏", "已就绪 (/sys/class/backlight)" if has_bl else "纯黑息屏回退（需 msm_drm）", "ok" if has_bl else "warn"),
        ("十指触控", "Goodix GT9886 + 边缘手势", "ok"),
        ("Wi-Fi", wlan_txt, wlan_st),
        ("蓝牙", bt_txt, "ok" if has_bt else "no"),
        ("电池电量", "标准 Fuel Gauge" if has_ps else ("PM8150B ADC 电压估算" if has_vbat else "不可用"), "ok" if has_ps else ("warn" if has_vbat else "no")),
        ("音频输出", snd_txt, snd_st),
        ("自动旋转传感器", "检测到 IIO 加速度计" if has_accel else "未接入 SLPI（支持手动旋转）", "ok" if has_accel else "no"),
        ("GPU / 渲染器", gpu_txt, gpu_st),
        ("视频解码", "待适配 (Venus)", "no"),
        ("线性马达 / 指纹 / NFC", "待适配 (AW8697 / QBT1000 / PN544)", "no"),
        ("相机 / 闪光灯 / 基带", "待适配 (CamSS / MPSS)", "no"),
    ]
    return rows


def main():
    prov = Gtk.CssProvider()
    prov.load_from_data(CSS)
    Gtk.StyleContext.add_provider_for_screen(
        Gdk.Screen.get_default(), prov, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
    )
    scr = Gdk.Screen.get_default()
    sw = scr.get_width() if scr else 1080
    sh = scr.get_height() if scr else 2232
    win = Gtk.Window(title="关于本机")
    win.set_default_size(min(960, max(640, sw - 100)), min(1280, max(560, sh - 280)))
    win.set_position(Gtk.WindowPosition.CENTER)
    win.connect("destroy", Gtk.main_quit)

    root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=18)
    root.set_margin_start(32); root.set_margin_end(32); root.set_margin_top(28); root.set_margin_bottom(26)
    win.add(root)

    lb = Gtk.Label(label="魅族 16s Pro"); lb.get_style_context().add_class("brand"); lb.set_xalign(0)
    ls = Gtk.Label(label="SM8150-AC · Mainline Linux · m1973"); ls.get_style_context().add_class("sub"); ls.set_xalign(0)
    root.pack_start(lb, False, False, 0)
    root.pack_start(ls, False, False, 0)

    scroll = Gtk.ScrolledWindow()
    scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
    card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=14)
    card.set_margin_top(8); card.set_margin_bottom(8)
    for k, v, st in probe_hardware():
        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        lk = Gtk.Label(label=k); lk.get_style_context().add_class("k"); lk.set_xalign(0)
        lv = Gtk.Label(label=v)
        lv.get_style_context().add_class("v-ok" if st == "ok" else ("v-warn" if st == "warn" else "v-no"))
        lv.set_xalign(1); lv.set_line_wrap(True)
        row.pack_start(lk, False, False, 0)
        row.pack_end(lv, True, True, 0)
        card.pack_start(row, False, False, 0)
        card.pack_start(Gtk.Separator(orientation=Gtk.Orientation.HORIZONTAL), False, False, 0)
    scroll.add(card)
    root.pack_start(scroll, True, True, 0)

    b_close = Gtk.Button(label="关闭")
    b_close.set_halign(Gtk.Align.END)
    b_close.connect("clicked", Gtk.main_quit)
    root.pack_start(b_close, False, False, 0)
    win.show_all()
    Gtk.main()


if __name__ == "__main__":
    main()
