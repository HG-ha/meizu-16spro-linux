#!/bin/sh
# Honest Wi-Fi settings launcher for Meizu 16s Pro (m1973)
# Opens nm-connection-editor directly once a wireless iface (wlan*) is active;
# otherwise displays a clean dark status notice instead of confusing/empty UI.
export DISPLAY="${DISPLAY:-:0}"
export HOME="${HOME:-/root}"

if ls /sys/class/net/wl* >/dev/null 2>&1; then
    exec nm-connection-editor
fi

exec python3 - <<'PY'
import subprocess
import gi
gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, Gtk

css = b"""
window { background-color: #0C0C0E; border: 1px solid #26262A; }
label.title { color: #ECEBE6; font-family: "Noto Sans CJK SC", sans-serif; font-size: 36px; font-weight: 600; }
label.body { color: #A6A5A0; font-family: "Noto Sans CJK SC", sans-serif; font-size: 26px; }
button { background-color: #18181B; background-image: none; border: 1px solid #2A2A30; border-radius: 18px; color: #ECEBE6; padding: 18px 26px; font-family: "Noto Sans CJK SC", sans-serif; font-size: 27px; font-weight: 600; box-shadow: none; text-shadow: none; }
button:hover, button:active { background-color: #242428; }
"""
prov = Gtk.CssProvider()
prov.load_from_data(css)
Gtk.StyleContext.add_provider_for_screen(Gdk.Screen.get_default(), prov, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)

win = Gtk.Window(title="Wi-Fi 与网络设置")
win.set_default_size(940, -1)
win.set_position(Gtk.WindowPosition.CENTER)
win.set_resizable(False)
win.connect("destroy", Gtk.main_quit)

box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=18)
box.set_margin_start(34); box.set_margin_end(34); box.set_margin_top(32); box.set_margin_bottom(30)

t = Gtk.Label(label="Wi-Fi 硬件驱动适配中")
t.get_style_context().add_class("title")
t.set_xalign(0)
b = Gtk.Label(label="当前内核尚未检测到 wlan 无线网卡接口（WCN3990 / ath10k_snoc 正在调试）。\nUSB 网络 (172.16.42.1) 可用于调试与文件传输。")
b.get_style_context().add_class("body")
b.set_line_wrap(True)
b.set_xalign(0)

btns = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
btns.set_halign(Gtk.Align.END)
b_adv = Gtk.Button(label="打开高级网络设置")
b_adv.connect("clicked", lambda *_: (subprocess.Popen(["nm-connection-editor"]), Gtk.main_quit()))
b_ok = Gtk.Button(label="知道了")
b_ok.connect("clicked", Gtk.main_quit)
btns.pack_start(b_adv, False, False, 0)
btns.pack_start(b_ok, False, False, 0)

box.pack_start(t, False, False, 0)
box.pack_start(b, False, False, 0)
box.pack_start(btns, False, False, 6)
win.add(box)
win.show_all()
Gtk.main()
PY
