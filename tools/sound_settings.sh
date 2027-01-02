#!/usr/bin/env python3
"""
Flyme-inspired OLED Sound & Volume Control Panel for Meizu 16s Pro (m1973).
- Live PipeWire / WirePlumber sink switcher (BT A2DP / USB / ALSA) with pactl fallback.
- Interactive volume slider, mute toggle, quick presets synced with /tmp/m1973_volume.
- Single-instance lock; enumerates all /proc/asound/card* devices honestly.
"""
import glob
import os
import re
import subprocess
import threading

os.environ.setdefault("DISPLAY", ":0")
os.environ.setdefault("HOME", "/root")
os.environ["XDG_RUNTIME_DIR"] = os.environ.get("XDG_RUNTIME_DIR") or "/tmp/runtime-root"
os.environ.setdefault("LANG", "zh_CN.UTF-8")
os.environ.setdefault("LC_ALL", "zh_CN.UTF-8")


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


inject_dbus_env()

import gi
gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, GLib, Gtk

PID_FILE = "/run/m1973_sound_ui.pid"
STATE_FILE = "/tmp/m1973_volume"
CSS = b"""
window { background-color: #0C0C0E; color: #ECEBE6; }
label.title { color: #ECEBE6; font-family: "Noto Sans CJK SC", sans-serif; font-size: 36px; font-weight: 600; }
label.sub { color: #84837E; font-family: "Noto Sans CJK SC", sans-serif; font-size: 21px; }
label.sec { color: #9A9994; font-family: "Noto Sans CJK SC", sans-serif; font-size: 21px; font-weight: 600; }
label.val { color: #ECEBE6; font-family: "Noto Sans CJK SC", sans-serif; font-size: 56px; font-weight: 600; }
label.card-title { color: #ECEBE6; font-family: "Noto Sans CJK SC", sans-serif; font-size: 24px; font-weight: 600; }
label.hint { color: #8C8B86; font-family: "Noto Sans CJK SC", sans-serif; font-size: 20px; }
label.sink-name { color: #ECEBE6; font-family: "Noto Sans CJK SC", sans-serif; font-size: 24px; font-weight: 600; }
label.sink-tag { color: #9A9994; font-family: "Noto Sans CJK SC", sans-serif; font-size: 19px; }
label.sink-tag-active { color: #8CB893; font-family: "Noto Sans CJK SC", sans-serif; font-size: 19px; font-weight: 600; }
box.card { background-color: #131317; border: 1px solid #24242C; border-radius: 20px; padding: 18px 22px; }
button {
    background-color: #16161A; background-image: none; border: 1px solid #26262E;
    border-radius: 18px; color: #ECEBE6; padding: 14px 18px; min-height: 54px;
    font-family: "Noto Sans CJK SC", sans-serif; font-size: 23px; font-weight: 600;
    box-shadow: none; text-shadow: none;
}
button:hover, button:active { background-color: #23232A; border-color: #3A3A44; }
button.preset-active { background-color: #211513; border-color: #C84B31; color: #FFFFFF; }
button.sink-row { border-radius: 18px; padding: 14px 20px; background-color: #131317; }
button.sink-row-active { background-color: #161F18; border-color: #3B5A42; }
scale trough { min-height: 16px; border-radius: 8px; background-color: #1E1E24; }
scale highlight { min-height: 16px; border-radius: 8px; background-color: #C84B31; }
scale slider { min-width: 38px; min-height: 38px; border-radius: 19px; background-color: #ECEBE6; }
"""


def ensure_single_instance():
    if os.path.exists(PID_FILE):
        try:
            old_pid = int(open(PID_FILE).read().strip())
            if old_pid != os.getpid() and os.path.exists(f"/proc/{old_pid}"):
                subprocess.run(["xdotool", "search", "--name", "声音与音量", "windowactivate"],
                               stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                return False
        except Exception:
            pass
    try:
        with open(PID_FILE, "w") as f:
            f.write(str(os.getpid()))
    except OSError:
        pass
    return True


def run_cmd(args, timeout=3):
    inject_dbus_env()
    env = os.environ.copy()
    env.setdefault("HOME", "/root")
    env.setdefault("XDG_RUNTIME_DIR", "/tmp/runtime-root")
    try:
        p = subprocess.run(args, env=env, stdin=subprocess.DEVNULL,
                           capture_output=True, text=True, timeout=timeout)
        return p.returncode, (p.stdout or "").strip(), (p.stderr or "").strip()
    except Exception as e:
        return 1, "", str(e)


def persist_volume():
    if os.path.exists("/usr/local/bin/m1973-persist-save"):
        try:
            subprocess.Popen(
                ["/usr/local/bin/m1973-persist-save", "volume"],
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
        except OSError:
            pass


def list_alsa_cards():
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
            try:
                dev_p = os.path.realpath(f"/sys/class/sound/{cid}/device")
                is_usb = "usb" in dev_p.lower()
            except OSError:
                is_usb = False
        cards.append({"id": cid, "name": name, "usb": is_usb})
    return cards


def classify_sink_tag(text):
    low = (text or "").lower()
    if any(k in low for k in ("bluez", "bluetooth", "a2dp", "headset", "headphone", "airpods", "earbud")):
        return "蓝牙 A2DP"
    if "usb" in low:
        return "USB 音频"
    return "内置声卡"


def query_audio_state():
    """Return dict: backend ('wpctl'|'pactl'|None), sinks (list), vol (int|None), muted (bool), cards (list)."""
    cards = list_alsa_cards()
    sinks = []
    vol = None
    muted = False
    backend = None

    rc, out, _ = run_cmd(["wpctl", "status"], timeout=3)
    if rc == 0 and out:
        backend = "wpctl"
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
                m = re.match(r"^(\*)?\s*(\d+)\.\s*(.+?)(?:\s+\[vol:\s*([0-9.]+)(\s+MUTED)?\])?$", ln)
                if m:
                    is_def = bool(m.group(1))
                    sid = m.group(2)
                    sname = m.group(3).strip()
                    svol = int(round(float(m.group(4)) * 100)) if m.group(4) else None
                    smuted = bool(m.group(5))
                    hint_txt = sname
                    rc_i, out_i, _ = run_cmd(["wpctl", "inspect", sid], timeout=2)
                    if rc_i == 0 and out_i:
                        hint_txt = f"{sname} {out_i}"
                    sinks.append({
                        "id": sid,
                        "name": sname,
                        "default": is_def,
                        "vol": svol,
                        "muted": smuted,
                        "tag": classify_sink_tag(hint_txt),
                        "backend": "wpctl",
                    })
        rc_v, out_v, _ = run_cmd(["wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"], timeout=2)
        if rc_v == 0 and out_v:
            mv = re.search(r"Volume:\s*([0-9.]+)", out_v)
            if mv:
                vol = max(0, min(100, int(round(float(mv.group(1)) * 100))))
            muted = "MUTED" in out_v.upper()
        return {"backend": backend, "sinks": sinks, "vol": vol, "muted": muted, "cards": cards}

    rc_d, out_d, _ = run_cmd(["pactl", "get-default-sink"], timeout=2)
    rc_l, out_l, _ = run_cmd(["pactl", "list", "sinks"], timeout=3)
    if rc_l == 0 and out_l:
        backend = "pactl"
        def_name = out_d.strip() if rc_d == 0 else ""
        cur = None
        for raw in out_l.splitlines():
            s = raw.strip()
            if s.startswith("Sink #"):
                if cur and cur.get("name"):
                    cur["tag"] = classify_sink_tag(f"{cur['name']} {cur['desc']} {cur.get('extra', '')}")
                    sinks.append(cur)
                cur = {"id": "", "name": "", "desc": "", "default": False, "vol": None, "muted": False, "extra": "", "backend": "pactl"}
            elif cur is not None:
                if s.startswith("Name:"):
                    cur["id"] = s.split(":", 1)[1].strip()
                    cur["default"] = (cur["id"] == def_name)
                elif s.startswith("Description:"):
                    cur["desc"] = s.split(":", 1)[1].strip()
                    cur["name"] = cur["desc"]
                elif s.startswith("Mute:"):
                    cur["muted"] = ("yes" in s.lower())
                elif s.startswith("Volume:") and cur["vol"] is None:
                    mp = re.search(r"(\d+)%", s)
                    if mp:
                        cur["vol"] = max(0, min(100, int(mp.group(1))))
                elif any(k in s for k in ("device.bus", "api.bluez5", "media.class", "node.name")):
                    cur["extra"] += " " + s
        if cur and cur.get("id"):
            if not cur["name"]:
                cur["name"] = cur["id"]
            cur["tag"] = classify_sink_tag(f"{cur['id']} {cur['name']} {cur.get('extra', '')}")
            sinks.append(cur)
        for sk in sinks:
            if sk["default"]:
                vol = sk["vol"]
                muted = sk["muted"]
                break
        return {"backend": backend, "sinks": sinks, "vol": vol, "muted": muted, "cards": cards}

    return {"backend": None, "sinks": [], "vol": None, "muted": False, "cards": cards}


def read_vol():
    try:
        return max(0, min(100, int(open(STATE_FILE).read().strip())))
    except Exception:
        return 60


def apply_volume_cmd(val):
    for cmd in (
        ["wpctl", "set-volume", "--limit", "1.0", "@DEFAULT_AUDIO_SINK@", f"{val}%"],
        ["pactl", "set-sink-volume", "@DEFAULT_SINK@", f"{val}%"],
        ["amixer", "-q", "sset", "Master", f"{val}%"],
    ):
        rc, _, _ = run_cmd(cmd, timeout=2)
        if rc == 0:
            return


def apply_mute_toggle():
    for cmd in (
        ["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"],
        ["pactl", "set-sink-mute", "@DEFAULT_SINK@", "toggle"],
        ["amixer", "-q", "sset", "Master", "toggle"],
    ):
        rc, _, _ = run_cmd(cmd, timeout=2)
        if rc == 0:
            return


def write_vol(val):
    val = max(0, min(100, int(val)))
    try:
        with open(STATE_FILE, "w") as f:
            f.write(str(val))
    except OSError:
        pass
    threading.Thread(target=apply_volume_cmd, args=(val,), daemon=True).start()
    return val


class SoundApp:
    def __init__(self):
        prov = Gtk.CssProvider()
        prov.load_from_data(CSS)
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(), prov, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
        )
        scr = Gdk.Screen.get_default()
        sw = scr.get_width() if scr else 1080
        sh = scr.get_height() if scr else 2232
        self._syncing = False
        self._persist_timer = None
        self._muted = False
        self._backend = None

        self.win = Gtk.Window(title="声音与音量")
        self.win.set_default_size(min(940, max(640, sw - 100)), min(1240, max(560, sh - 280)))
        self.win.set_position(Gtk.WindowPosition.CENTER)
        self.win.connect("destroy", self.on_destroy)

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=16)
        root.set_margin_start(32); root.set_margin_end(32)
        root.set_margin_top(26); root.set_margin_bottom(26)
        self.win.add(root)

        lt = Gtk.Label(label="声音与音量"); lt.get_style_context().add_class("title"); lt.set_xalign(0)
        self.l_sub = Gtk.Label(label="正在检测音频服务与输出设备…")
        self.l_sub.get_style_context().add_class("sub"); self.l_sub.set_xalign(0)
        root.pack_start(lt, False, False, 0); root.pack_start(self.l_sub, False, False, 0)

        vol_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=14)
        vol = read_vol()
        self.l_val = Gtk.Label(label="静音" if vol == 0 else f"{vol}%")
        self.l_val.get_style_context().add_class("val")
        self.l_val.set_xalign(0)
        self.b_mute = Gtk.Button(label="静音开关")
        self.b_mute.set_valign(Gtk.Align.CENTER)
        self.b_mute.connect("clicked", self.on_toggle_mute)
        vol_row.pack_start(self.l_val, True, True, 0)
        vol_row.pack_end(self.b_mute, False, False, 0)
        root.pack_start(vol_row, False, False, 2)

        self.scale = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, 0, 100, 1)
        self.scale.set_draw_value(False)
        self.scale.set_value(vol)
        self.scale.connect("value-changed", self.on_change)
        root.pack_start(self.scale, False, False, 0)

        presets = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        presets.set_homogeneous(True)
        self.preset_btns = {}
        for v, txt in ((0, "静音"), (25, "25%"), (50, "50%"), (75, "75%"), (100, "最大")):
            b = Gtk.Button(label=txt)
            b.connect("clicked", lambda _b, val=v: self.scale.set_value(val))
            self.preset_btns[v] = b
            presets.pack_start(b, True, True, 0)
        root.pack_start(presets, False, False, 2)
        self._sync_preset_styles(vol)

        ls_sec = Gtk.Label(label="输出设备（点击切换）")
        ls_sec.get_style_context().add_class("sec"); ls_sec.set_xalign(0)
        root.pack_start(ls_sec, False, False, 0)

        scroll = Gtk.ScrolledWindow()
        scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        self.sink_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        scroll.add(self.sink_box)
        root.pack_start(scroll, True, True, 0)

        card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        card.get_style_context().add_class("card")
        self.l_card_title = Gtk.Label(label="硬件声卡状态：检测中…")
        self.l_card_title.get_style_context().add_class("card-title"); self.l_card_title.set_xalign(0)
        self.l_card_hint = Gtk.Label(label="")
        self.l_card_hint.get_style_context().add_class("hint"); self.l_card_hint.set_line_wrap(True); self.l_card_hint.set_xalign(0)
        card.pack_start(self.l_card_title, False, False, 0)
        card.pack_start(self.l_card_hint, False, False, 0)
        root.pack_start(card, False, False, 2)

        act = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        self.b_adv = Gtk.Button(label="高级混音器")
        self.b_adv.connect("clicked", lambda *_: subprocess.Popen(["pavucontrol"]))
        self.b_refresh = Gtk.Button(label="刷新")
        self.b_refresh.connect("clicked", lambda *_: self.refresh())
        b_close = Gtk.Button(label="关闭")
        b_close.connect("clicked", self.on_destroy)
        act.pack_start(self.b_adv, False, False, 0)
        act.pack_start(self.b_refresh, False, False, 0)
        act.pack_end(b_close, False, False, 0)
        root.pack_start(act, False, False, 2)

        self.win.show_all()
        self.b_adv.hide()
        self.refresh()

    def _schedule_persist(self):
        if self._persist_timer is not None:
            GLib.source_remove(self._persist_timer)
        def _fire():
            self._persist_timer = None
            persist_volume()
            return False
        self._persist_timer = GLib.timeout_add(600, _fire)

    def _sync_preset_styles(self, vol):
        for v, b in self.preset_btns.items():
            ctx = b.get_style_context()
            ctx.add_class("preset-active") if vol == v else ctx.remove_class("preset-active")

    def _update_vol_label(self, val):
        if self._muted:
            self.l_val.set_text(f"已静音 ({val}%)")
            self.b_mute.get_style_context().add_class("preset-active")
            self.b_mute.set_label("取消静音")
        else:
            self.l_val.set_text("静音" if val == 0 else f"{val}%")
            self.b_mute.get_style_context().remove_class("preset-active")
            self.b_mute.set_label("静音")

    def refresh(self):
        self.b_refresh.set_sensitive(False)
        def worker():
            st = query_audio_state()
            GLib.idle_add(self._apply_state, st)
        threading.Thread(target=worker, daemon=True).start()

    def _apply_state(self, st):
        self.b_refresh.set_sensitive(True)
        self._backend = st["backend"]
        cards = st["cards"]
        sinks = st["sinks"]
        self._muted = bool(st["muted"])

        if self._backend is not None:
            self.b_adv.show()
            bname = "PipeWire / WirePlumber" if self._backend == "wpctl" else "PulseAudio"
            self.l_sub.set_text(f"{bname} · {len(sinks)} 个输出设备")
        else:
            self.b_adv.hide()
            self.l_sub.set_text("目标音量调节 · 未检测到活跃音频服务")

        if st["vol"] is not None:
            self._syncing = True
            self.scale.set_value(st["vol"])
            self._syncing = False
            self._sync_preset_styles(st["vol"])
            self._update_vol_label(st["vol"])
        else:
            self._update_vol_label(round(self.scale.get_value()))

        for ch in self.sink_box.get_children():
            self.sink_box.remove(ch)

        if sinks:
            for sk in sinks:
                btn = Gtk.Button()
                btn.get_style_context().add_class("sink-row")
                if sk["default"]:
                    btn.get_style_context().add_class("sink-row-active")
                box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
                ln = Gtk.Label(label=sk["name"])
                ln.get_style_context().add_class("sink-name"); ln.set_xalign(0); ln.set_line_wrap(True)
                meta_parts = [sk["tag"]]
                if sk["default"]:
                    meta_parts.append("当前默认")
                if sk["muted"]:
                    meta_parts.append("已静音")
                elif sk["vol"] is not None:
                    meta_parts.append(f"音量 {sk['vol']}%")
                lm = Gtk.Label(label=" · ".join(meta_parts))
                lm.get_style_context().add_class("sink-tag-active" if sk["default"] else "sink-tag")
                lm.set_xalign(0)
                box.pack_start(ln, False, False, 0); box.pack_start(lm, False, False, 0)
                btn.add(box)
                btn.connect("clicked", lambda _b, s=sk: self.on_select_sink(s))
                self.sink_box.pack_start(btn, False, False, 0)
        else:
            empty = Gtk.Label(
                label=(
                    "暂未检测到蓝牙耳机 / USB 音频 / ALSA 输出节点。\n连接蓝牙音频设备或插入 USB 声卡后点击「刷新」。"
                )
            )
            empty.get_style_context().add_class("hint"); empty.set_line_wrap(True); empty.set_xalign(0)
            self.sink_box.pack_start(empty, False, False, 8)
        self.sink_box.show_all()

        if cards:
            desc = ", ".join(f"{c['name']}({'USB' if c['usb'] else 'ALSA'})" for c in cards)
            self.l_card_title.set_text(f"ALSA 声卡：{desc}")
            self.l_card_hint.set_text("支持点击上方列表即时切换蓝牙 A2DP / USB 音频 / 内置声卡，或打开「高级混音器」。")
        elif sinks:
            self.l_card_title.set_text("音频输出已就绪（蓝牙 / 虚拟通道）")
            self.l_card_hint.set_text("内置 CS35L41 / AQT1000 / ADSP 扬声器驱动仍待适配，当前可通过蓝牙或 USB 声卡输出。")
        else:
            self.l_card_title.set_text("硬件声卡状态：待适配（CS35L41 / AQT1000 / ADSP）")
            self.l_card_hint.set_text("滑块与侧边音量键会持久保存目标音量；连接蓝牙耳机或 USB 声卡后自动生效。")
        return False

    def on_select_sink(self, sk):
        def worker():
            if sk["backend"] == "wpctl":
                run_cmd(["wpctl", "set-default", str(sk["id"])], timeout=3)
            else:
                run_cmd(["pactl", "set-default-sink", str(sk["id"])], timeout=3)
            GLib.timeout_add(250, lambda: (self.refresh(), False)[1])
        threading.Thread(target=worker, daemon=True).start()

    def on_toggle_mute(self, *_):
        def worker():
            apply_mute_toggle()
            GLib.timeout_add(150, lambda: (self.refresh(), False)[1])
        threading.Thread(target=worker, daemon=True).start()

    def on_change(self, _w):
        if self._syncing:
            return
        val = write_vol(round(self.scale.get_value()))
        self._muted = False if val > 0 else self._muted
        self._update_vol_label(val)
        self._sync_preset_styles(val)
        self._schedule_persist()

    def on_destroy(self, *_):
        if self._persist_timer is not None:
            GLib.source_remove(self._persist_timer)
            self._persist_timer = None
            persist_volume()
        try:
            if os.path.exists(PID_FILE) and open(PID_FILE).read().strip() == str(os.getpid()):
                os.remove(PID_FILE)
        except OSError:
            pass
        Gtk.main_quit()


if __name__ == "__main__":
    if ensure_single_instance():
        SoundApp()
        Gtk.main()
