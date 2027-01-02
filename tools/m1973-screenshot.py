#!/usr/bin/env python3
"""
Touch-friendly OLED Screenshot Tool for Meizu 16s Pro (m1973).
Saves directly to /root/Pictures with timestamp and shows a crisp confirmation toast.
"""
import datetime
import os
import subprocess
import threading

os.environ.setdefault("DISPLAY", ":0")
os.environ.setdefault("HOME", "/root")
os.environ.setdefault("XDG_RUNTIME_DIR", "/tmp/runtime-root")
os.environ.setdefault("LANG", "zh_CN.UTF-8")
os.environ.setdefault("LC_ALL", "zh_CN.UTF-8")

import gi
gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, GLib, Gtk

PIC_DIR = "/root/Pictures"
CSS = b"""
window { background-color: #0C0C0E; color: #ECEBE6; }
label.title { color: #ECEBE6; font-family: "Noto Sans CJK SC", sans-serif; font-size: 36px; font-weight: 600; }
label.sub { color: #84837E; font-family: "Noto Sans CJK SC", sans-serif; font-size: 21px; }
button {
    background-color: #16161A; background-image: none; border: 1px solid #26262E;
    border-radius: 20px; color: #ECEBE6; padding: 20px 24px; min-height: 68px;
    font-family: "Noto Sans CJK SC", sans-serif; font-size: 26px; font-weight: 600;
    box-shadow: none; text-shadow: none;
}
button.primary { background-color: #C84B31; border-color: #D95B40; color: #FFFFFF; }
"""


def main():
    os.makedirs(PIC_DIR, exist_ok=True)
    prov = Gtk.CssProvider(); prov.load_from_data(CSS)
    Gtk.StyleContext.add_provider_for_screen(
        Gdk.Screen.get_default(), prov, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
    )
    win = Gtk.Window(title="截屏")
    win.set_default_size(860, -1)
    win.set_position(Gtk.WindowPosition.CENTER)
    win.connect("destroy", Gtk.main_quit)

    root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=18)
    root.set_margin_start(32); root.set_margin_end(32)
    root.set_margin_top(28); root.set_margin_bottom(28)
    win.add(root)

    lt = Gtk.Label(label="屏幕截图"); lt.get_style_context().add_class("title"); lt.set_xalign(0)
    ls = Gtk.Label(label=f"保存位置：{PIC_DIR}"); ls.get_style_context().add_class("sub"); ls.set_xalign(0)
    root.pack_start(lt, False, False, 0); root.pack_start(ls, False, False, 0)

    def capture(delay_sec):
        win.hide()
        def worker():
            import time
            time.sleep(max(0.4, delay_sec))
            ts = datetime.datetime.now().strftime("%Y%m%d_%H%M%S")
            dst = os.path.join(PIC_DIR, f"screenshot_{ts}.png")
            rc = subprocess.call(["xfce4-screenshooter", "-f", "-s", dst],
                                 stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            if rc == 0:
                subprocess.Popen(["notify-send", "截屏已保存", dst],
                                 stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            GLib.idle_add(Gtk.main_quit)
        threading.Thread(target=worker, daemon=True).start()

    b_now = Gtk.Button(label="立即全屏截图")
    b_now.get_style_context().add_class("primary")
    b_now.connect("clicked", lambda *_: capture(0.5))
    b_d3 = Gtk.Button(label="延时 3 秒截图")
    b_d3.connect("clicked", lambda *_: capture(3.0))
    b_open = Gtk.Button(label="打开图片目录")
    b_open.connect("clicked", lambda *_: (subprocess.Popen(["thunar", PIC_DIR]), Gtk.main_quit()))
    b_cancel = Gtk.Button(label="取消")
    b_cancel.connect("clicked", Gtk.main_quit)

    for b in (b_now, b_d3, b_open, b_cancel):
        root.pack_start(b, False, False, 0)
    win.show_all()
    Gtk.main()


if __name__ == "__main__":
    main()
