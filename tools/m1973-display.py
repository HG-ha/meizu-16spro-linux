#!/usr/bin/env python3
"""
Flyme-inspired OLED Display & Screen Rotation Settings for Meizu 16s Pro (m1973).
Real hardware brightness slider when /sys/class/backlight/* exists; honest status otherwise.
"""
import glob
import json
import os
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
label.title { color: #ECEBE6; font-family: "Noto Sans CJK SC", sans-serif; font-size: 36px; font-weight: 600; }
label.sec { color: #9A9994; font-family: "Noto Sans CJK SC", sans-serif; font-size: 22px; font-weight: 600; }
label.body { color: #C2C1BC; font-family: "Noto Sans CJK SC", sans-serif; font-size: 24px; }
label.hint { color: #7C7B76; font-family: "Noto Sans CJK SC", sans-serif; font-size: 20px; }
button {
    background-color: #151519; background-image: none; border: 1px solid #26262E;
    border-radius: 18px; color: #ECEBE6; padding: 18px 20px;
    font-family: "Noto Sans CJK SC", sans-serif; font-size: 26px; font-weight: 600;
    box-shadow: none; text-shadow: none;
}
button.active-rot { background-color: #211513; border-color: #C84B31; color: #FFFFFF; }
scale trough { min-height: 14px; border-radius: 7px; background-color: #1E1E24; }
scale highlight { min-height: 14px; border-radius: 7px; background-color: #C84B31; }
scale slider { min-width: 34px; min-height: 34px; border-radius: 17px; background-color: #ECEBE6; }
"""


def find_backlight():
    for d in sorted(glob.glob("/sys/class/backlight/*")):
        bp = os.path.join(d, "brightness")
        mp = os.path.join(d, "max_brightness")
        if os.path.exists(bp) and os.path.exists(mp):
            try:
                cur = int(open(bp).read().strip())
                mx = int(open(mp).read().strip())
                return d, cur, max(1, mx)
            except Exception:
                continue
    return None, 0, 1


def rot_status():
    try:
        out = subprocess.check_output(["/usr/local/bin/m1973-rotate", "status"], text=True)
        return json.loads(out)
    except Exception:
        return {"rotation": "normal", "live_capable": False, "accel": False}


def main():
    prov = Gtk.CssProvider()
    prov.load_from_data(CSS)
    Gtk.StyleContext.add_provider_for_screen(
        Gdk.Screen.get_default(), prov, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
    )
    win = Gtk.Window(title="显示与屏幕旋转")
    scr = Gdk.Screen.get_default()
    sw = scr.get_width() if scr else 1080
    win.set_default_size(min(940, max(640, sw - 96)), -1)
    win.set_position(Gtk.WindowPosition.CENTER)
    win.connect("destroy", Gtk.main_quit)

    root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=20)
    root.set_margin_start(32); root.set_margin_end(32); root.set_margin_top(28); root.set_margin_bottom(28)
    win.add(root)

    lt = Gtk.Label(label="显示与旋转"); lt.get_style_context().add_class("title"); lt.set_xalign(0)
    root.pack_start(lt, False, False, 0)

    # Backlight section
    s1 = Gtk.Label(label="硬件亮度"); s1.get_style_context().add_class("sec"); s1.set_xalign(0)
    root.pack_start(s1, False, False, 0)
    bl_dir, bl_cur, bl_max = find_backlight()
    if bl_dir:
        sc = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, 1, 100, 1)
        sc.set_draw_value(True)
        sc.set_value(max(1, min(100, int(round(bl_cur * 100.0 / bl_max)))))
        def on_bl(_w):
            v = int(round(sc.get_value() * bl_max / 100.0))
            v = max(1, min(bl_max, v))
            try:
                with open(os.path.join(bl_dir, "brightness"), "w") as f:
                    f.write(str(v))
            except OSError:
                pass
        sc.connect("value-changed", on_bl)
        root.pack_start(sc, False, False, 0)
    else:
        nb = Gtk.Label(label="当前运行于 simpledrm；加载 msm_drm 驱动后启用真实亮度与硬件息屏。")
        nb.get_style_context().add_class("hint"); nb.set_line_wrap(True); nb.set_xalign(0)
        root.pack_start(nb, False, False, 0)

    # Rotation section
    st = rot_status()
    s2 = Gtk.Label(label="屏幕方向"); s2.get_style_context().add_class("sec"); s2.set_xalign(0)
    root.pack_start(s2, False, False, 4)

    msg = Gtk.Label(
        label=(
            "支持 XRandR 瞬时旋转（触控、壁纸与键盘自动同步）。"
            if st.get("live_capable")
            else "当前 fbdev 驱动将在重启桌面后应用所选方向（加载 msm_drm 后支持瞬时旋转）。"
        )
    )
    msg.get_style_context().add_class("hint"); msg.set_line_wrap(True); msg.set_xalign(0)
    root.pack_start(msg, False, False, 0)

    grid = Gtk.Grid()
    grid.set_row_spacing(12); grid.set_column_spacing(12); grid.set_column_homogeneous(True)
    btns = {}

    def apply_rot(mode):
        try:
            out = subprocess.check_output(["/usr/local/bin/m1973-rotate", mode], text=True)
            info = json.loads(out)
            msg.set_text(info.get("message", ""))
            for k, b in btns.items():
                ctx = b.get_style_context()
                ctx.add_class("active-rot") if k == mode else ctx.remove_class("active-rot")
        except Exception as e:
            msg.set_text(f"旋转失败：{e}")

    specs = [
        ("normal", "竖屏 0°", 0, 0),
        ("left", "横屏左 90°", 1, 0),
        ("right", "横屏右 270°", 0, 1),
        ("inverted", "倒置 180°", 1, 1),
    ]
    for mode, label, c, r in specs:
        b = Gtk.Button(label=label)
        if st.get("rotation") == mode:
            b.get_style_context().add_class("active-rot")
        b.connect("clicked", lambda _b, m=mode: apply_rot(m))
        btns[mode] = b
        grid.attach(b, c, r, 1, 1)
    root.pack_start(grid, False, False, 0)

    # Auto-rotate honest status
    s3 = Gtk.Label(label="自动旋转（重力传感器）"); s3.get_style_context().add_class("sec"); s3.set_xalign(0)
    root.pack_start(s3, False, False, 4)
    auto_lbl = Gtk.Label(
        label=("检测到加速度计 IIO 节点，可在后续启用守护进程联动。" if st.get("accel") else "尚未接入 SLPI 加速度计，请通过上方按钮或控制中心手动切换方向。")
    )
    auto_lbl.get_style_context().add_class("hint"); auto_lbl.set_line_wrap(True); auto_lbl.set_xalign(0)
    root.pack_start(auto_lbl, False, False, 0)

    b_close = Gtk.Button(label="关闭")
    b_close.set_halign(Gtk.Align.END)
    b_close.connect("clicked", Gtk.main_quit)
    root.pack_start(b_close, False, False, 4)

    win.show_all()
    Gtk.main()


if __name__ == "__main__":
    main()
