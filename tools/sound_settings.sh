#!/bin/sh
export DISPLAY="${DISPLAY:-:0}"
export HOME="${HOME:-/root}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/tmp/runtime-root}"

if [ -d /proc/asound/card0 ]; then
    exec pavucontrol
fi

exec python3 - <<'PY'
import gi
gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, Gtk

css = b"""
window { background-color: #0C0C0E; border: 1px solid #26262A; }
label.t { color: #ECEBE6; font-family: "Noto Sans CJK SC", sans-serif; font-size: 36px; font-weight: 600; }
label.b { color: #A6A5A0; font-family: "Noto Sans CJK SC", sans-serif; font-size: 25px; }
button { background-color: #18181B; background-image: none; border: 1px solid #2A2A30; border-radius: 18px; color: #ECEBE6; padding: 16px 26px; font-size: 26px; font-weight: 600; }
"""
prov = Gtk.CssProvider(); prov.load_from_data(css)
Gtk.StyleContext.add_provider_for_screen(Gdk.Screen.get_default(), prov, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
w = Gtk.Window(title="声音与音量控制")
w.set_default_size(900, -1); w.set_position(Gtk.WindowPosition.CENTER); w.set_resizable(False)
w.connect("destroy", Gtk.main_quit)
box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=18)
box.set_margin_start(34); box.set_margin_end(34); box.set_margin_top(30); box.set_margin_bottom(28)
lt = Gtk.Label(label="音频声卡尚未适配"); lt.get_style_context().add_class("t"); lt.set_xalign(0)
lb = Gtk.Label(label="硬件采用双 Cirrus CS35L41 功放 + Qualcomm AQT1000 / ADSP 音频子系统。\n目前尚未启用 ALSA 声卡节点；实体音量键仅记录目标音量。驱动就绪后本入口将直接打开音量混音器。"); lb.get_style_context().add_class("b"); lb.set_line_wrap(True); lb.set_xalign(0)
ok = Gtk.Button(label="知道了"); ok.set_halign(Gtk.Align.END); ok.connect("clicked", Gtk.main_quit)
box.pack_start(lt, False, False, 0); box.pack_start(lb, False, False, 0); box.pack_start(ok, False, False, 4)
w.add(box); w.show_all(); Gtk.main()
PY
