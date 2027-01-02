#!/usr/bin/env python3
"""
Flyme-inspired OLED Sound & Volume Control Panel for Meizu 16s Pro (m1973).
- Interactive volume slider + quick touch presets synced with /tmp/m1973_volume.
- Single-instance lock; honest CS35L41 / AQT1000 / ADSP audio driver status.
"""
import os
import subprocess

os.environ.setdefault("DISPLAY", ":0")
os.environ.setdefault("HOME", "/root")
os.environ.setdefault("XDG_RUNTIME_DIR", "/tmp/runtime-root")
os.environ.setdefault("LANG", "zh_CN.UTF-8")
os.environ.setdefault("LC_ALL", "zh_CN.UTF-8")

import gi
gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, Gtk

PID_FILE = "/run/m1973_sound_ui.pid"
STATE_FILE = "/tmp/m1973_volume"
CSS = b"""
window { background-color: #0C0C0E; color: #ECEBE6; }
label.title { color: #ECEBE6; font-family: "Noto Sans CJK SC", sans-serif; font-size: 36px; font-weight: 600; }
label.sub { color: #84837E; font-family: "Noto Sans CJK SC", sans-serif; font-size: 21px; }
label.val { color: #ECEBE6; font-family: "Noto Sans CJK SC", sans-serif; font-size: 56px; font-weight: 600; }
label.card-title { color: #ECEBE6; font-family: "Noto Sans CJK SC", sans-serif; font-size: 25px; font-weight: 600; }
label.hint { color: #8C8B86; font-family: "Noto Sans CJK SC", sans-serif; font-size: 21px; }
box.card { background-color: #131317; border: 1px solid #24242C; border-radius: 20px; padding: 20px 22px; }
button {
    background-color: #16161A; background-image: none; border: 1px solid #26262E;
    border-radius: 18px; color: #ECEBE6; padding: 14px 18px; min-height: 56px;
    font-family: "Noto Sans CJK SC", sans-serif; font-size: 23px; font-weight: 600;
    box-shadow: none; text-shadow: none;
}
button:hover, button:active { background-color: #23232A; border-color: #3A3A44; }
button.preset-active { background-color: #211513; border-color: #C84B31; color: #FFFFFF; }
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


def read_vol():
    try:
        return max(0, min(100, int(open(STATE_FILE).read().strip())))
    except Exception:
        return 60


def write_vol(val):
    val = max(0, min(100, int(val)))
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
            subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except OSError:
            pass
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
        self.has_card = os.path.exists("/proc/asound/card0")
        self.win = Gtk.Window(title="声音与音量")
        self.win.set_default_size(min(940, max(640, sw - 100)), -1)
        self.win.set_position(Gtk.WindowPosition.CENTER)
        self.win.connect("destroy", self.on_destroy)

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=20)
        root.set_margin_start(32); root.set_margin_end(32)
        root.set_margin_top(28); root.set_margin_bottom(28)
        self.win.add(root)

        lt = Gtk.Label(label="声音与音量"); lt.get_style_context().add_class("title"); lt.set_xalign(0)
        ls = Gtk.Label(label=("ALSA 音频输出已上线" if self.has_card else "目标音量调节 · 扬声器驱动适配中"))
        ls.get_style_context().add_class("sub"); ls.set_xalign(0)
        root.pack_start(lt, False, False, 0); root.pack_start(ls, False, False, 0)

        vol = read_vol()
        self.l_val = Gtk.Label(label=f"{vol}%")
        self.l_val.get_style_context().add_class("val")
        self.l_val.set_xalign(0)
        root.pack_start(self.l_val, False, False, 4)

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
        root.pack_start(presets, False, False, 4)
        self._sync_preset_styles(vol)

        card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        card.get_style_context().add_class("card")
        ct = Gtk.Label(label=("硬件声卡状态：已就绪" if self.has_card else "硬件声卡状态：待适配（CS35L41 / AQT1000 / ADSP）"))
        ct.get_style_context().add_class("card-title"); ct.set_xalign(0)
        ch = Gtk.Label(
            label=(
                "可通过下方「高级混音器」精细调节每个应用的输出通道。"
                if self.has_card
                else "当前内核尚未注册 ALSA 声卡节点，滑块和手机侧边音量键会保存目标音量；连接蓝牙耳机或后续启用 ADSP 音频驱动后自动生效。"
            )
        )
        ch.get_style_context().add_class("hint"); ch.set_line_wrap(True); ch.set_xalign(0)
        card.pack_start(ct, False, False, 0); card.pack_start(ch, False, False, 0)
        root.pack_start(card, False, False, 4)

        act = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        if self.has_card:
            b_adv = Gtk.Button(label="高级混音器")
            b_adv.connect("clicked", lambda *_: subprocess.Popen(["pavucontrol"]))
            act.pack_start(b_adv, False, False, 0)
        b_close = Gtk.Button(label="关闭")
        b_close.connect("clicked", self.on_destroy)
        act.pack_end(b_close, False, False, 0)
        root.pack_start(act, False, False, 4)
        self.win.show_all()

    def _sync_preset_styles(self, vol):
        for v, b in self.preset_btns.items():
            ctx = b.get_style_context()
            ctx.add_class("preset-active") if vol == v else ctx.remove_class("preset-active")

    def on_change(self, _w):
        val = write_vol(round(self.scale.get_value()))
        self.l_val.set_text("静音" if val == 0 else f"{val}%")
        self._sync_preset_styles(val)

    def on_destroy(self, *_):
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
