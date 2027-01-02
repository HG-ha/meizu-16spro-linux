#!/usr/bin/env python3
"""
Flyme-inspired OLED Bluetooth Control Panel for Meizu 16s Pro (m1973).
- Real WCN3998 BT 5.0 control via bluetoothctl (no tiny desktop blueman windows).
- Single-instance lock (brings existing window to front).
- Power switch, auto-scan, single-tap pair/connect/disconnect, forget device.
"""
import os
import re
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

PID_FILE = "/run/m1973_bt_ui.pid"
CSS = b"""
window { background-color: #0C0C0E; color: #ECEBE6; }
label.title { color: #ECEBE6; font-family: "Noto Sans CJK SC", sans-serif; font-size: 36px; font-weight: 600; }
label.sub { color: #84837E; font-family: "Noto Sans CJK SC", sans-serif; font-size: 21px; }
label.sec { color: #9A9994; font-family: "Noto Sans CJK SC", sans-serif; font-size: 21px; font-weight: 600; }
label.dev { color: #ECEBE6; font-family: "Noto Sans CJK SC", sans-serif; font-size: 27px; font-weight: 600; }
label.meta { color: #9A9994; font-family: "Noto Sans CJK SC", sans-serif; font-size: 20px; }
label.active-tag { color: #7B95B2; font-family: "Noto Sans CJK SC", sans-serif; font-size: 21px; font-weight: 600; }
button {
    background-color: #16161A; background-image: none; border: 1px solid #26262E;
    border-radius: 18px; color: #ECEBE6; padding: 14px 22px; min-height: 54px;
    font-family: "Noto Sans CJK SC", sans-serif; font-size: 24px; font-weight: 600;
    box-shadow: none; text-shadow: none;
}
button:hover, button:active { background-color: #23232A; border-color: #3A3A44; }
button.primary { background-color: #C84B31; border-color: #D95B40; color: #FFFFFF; }
button.dev-row { border-radius: 20px; padding: 18px 22px; background-color: #131317; }
button.dev-row-active { background-color: #141921; border-color: #3A506B; }
"""


def ensure_single_instance():
    if os.path.exists(PID_FILE):
        try:
            old_pid = int(open(PID_FILE).read().strip())
            if old_pid != os.getpid() and os.path.exists(f"/proc/{old_pid}"):
                subprocess.run(["xdotool", "search", "--name", "蓝牙设备", "windowactivate"],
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


def run_bt(args, timeout=12):
    try:
        p = subprocess.run(["bluetoothctl"] + args, stdin=subprocess.DEVNULL,
                           capture_output=True, text=True, timeout=timeout)
        return p.returncode, (p.stdout or "").strip(), (p.stderr or "").strip()
    except Exception as e:
        return 1, "", str(e)


def get_controller():
    rc, out, _ = run_bt(["list"], timeout=5)
    if rc != 0:
        return None
    for ln in out.splitlines():
        m = re.match(r"Controller\s+([0-9A-Fa-f:]{17})\s+(.*)", ln.strip())
        if m:
            return {"mac": m.group(1), "name": m.group(2).strip()}
    return None


def is_powered():
    rc, out, _ = run_bt(["show"], timeout=5)
    if rc != 0:
        return False
    return "Powered: yes" in out


def list_devices():
    rc, out, _ = run_bt(["devices"], timeout=6)
    if rc != 0:
        return []
    rc_p, out_p, _ = run_bt(["devices", "Paired"], timeout=5)
    paired = {ln.split()[1] for ln in out_p.splitlines() if ln.startswith("Device ") and len(ln.split()) >= 2} if rc_p == 0 else set()
    rc_c, out_c, _ = run_bt(["devices", "Connected"], timeout=5)
    connected = {ln.split()[1] for ln in out_c.splitlines() if ln.startswith("Device ") and len(ln.split()) >= 2} if rc_c == 0 else set()
    items = []
    for ln in out.splitlines():
        m = re.match(r"Device\s+([0-9A-Fa-f:]{17})\s*(.*)", ln.strip())
        if not m:
            continue
        mac = m.group(1)
        name = m.group(2).strip()
        # Hide anonymous raw MAC placeholders unless paired/connected
        if not name or name.replace("-", ":").upper() == mac.upper():
            if mac not in paired and mac not in connected:
                continue
            name = name or mac
        items.append({
            "mac": mac,
            "name": name,
            "paired": mac in paired,
            "connected": mac in connected,
        })
    items.sort(key=lambda x: (not x["connected"], not x["paired"], x["name"].lower()))
    return items


class BtApp:
    def __init__(self):
        prov = Gtk.CssProvider()
        prov.load_from_data(CSS)
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(), prov, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
        )
        scr = Gdk.Screen.get_default()
        sw = scr.get_width() if scr else 1080
        sh = scr.get_height() if scr else 2232
        self.win = Gtk.Window(title="蓝牙设备")
        self.win.set_default_size(min(980, max(640, sw - 96)), min(1320, max(560, sh - 260)))
        self.win.set_position(Gtk.WindowPosition.CENTER)
        self.win.connect("destroy", self.on_destroy)

        self.root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=18)
        self.root.set_margin_start(30); self.root.set_margin_end(30)
        self.root.set_margin_top(28); self.root.set_margin_bottom(26)
        self.win.add(self.root)

        hdr = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=14)
        titles = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        lt = Gtk.Label(label="蓝牙设备"); lt.get_style_context().add_class("title"); lt.set_xalign(0)
        self.l_sub = Gtk.Label(label="正在检测蓝牙适配器…"); self.l_sub.get_style_context().add_class("sub"); self.l_sub.set_xalign(0)
        titles.pack_start(lt, False, False, 0); titles.pack_start(self.l_sub, False, False, 0)
        hdr.pack_start(titles, True, True, 0)

        self.sw = Gtk.Switch()
        self.sw.set_valign(Gtk.Align.CENTER)
        self.sw.connect("state-set", self.on_toggle_power)
        hdr.pack_end(self.sw, False, False, 0)
        self.root.pack_start(hdr, False, False, 0)

        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        self.b_scan = Gtk.Button(label="扫描附近设备")
        self.b_scan.connect("clicked", lambda *_: self.do_scan())
        b_adv = Gtk.Button(label="高级")
        b_adv.connect("clicked", lambda *_: subprocess.Popen(["blueman-manager"]))
        b_close = Gtk.Button(label="关闭")
        b_close.connect("clicked", self.on_destroy)
        row.pack_start(self.b_scan, False, False, 0)
        row.pack_start(b_adv, False, False, 0)
        row.pack_end(b_close, False, False, 0)
        self.root.pack_start(row, False, False, 0)

        self.scroll = Gtk.ScrolledWindow()
        self.scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        self.list_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        self.scroll.add(self.list_box)
        self.root.pack_start(self.scroll, True, True, 0)

        self._updating_sw = False
        self._scanning = False
        self.refresh()
        self.win.show_all()

    def on_destroy(self, *_):
        try:
            if os.path.exists(PID_FILE) and open(PID_FILE).read().strip() == str(os.getpid()):
                os.remove(PID_FILE)
        except OSError:
            pass
        Gtk.main_quit()

    def clear_list(self):
        for ch in self.list_box.get_children():
            self.list_box.remove(ch)

    def show_message(self, title, body):
        self.clear_list()
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        box.set_margin_top(24); box.set_margin_start(8); box.set_margin_end(8)
        lt = Gtk.Label(label=title); lt.get_style_context().add_class("dev"); lt.set_xalign(0)
        lb = Gtk.Label(label=body); lb.get_style_context().add_class("meta"); lb.set_line_wrap(True); lb.set_xalign(0)
        box.pack_start(lt, False, False, 0); box.pack_start(lb, False, False, 0)
        self.list_box.pack_start(box, False, False, 0)
        self.list_box.show_all()

    def on_toggle_power(self, _sw, state):
        if self._updating_sw:
            return False
        def worker():
            run_bt(["power", "on" if state else "off"], timeout=8)
            GLib.idle_add(self.refresh)
        threading.Thread(target=worker, daemon=True).start()
        return False

    def do_scan(self):
        if self._scanning:
            return
        self._scanning = True
        self.b_scan.set_sensitive(False)
        self.l_sub.set_text("正在扫描附近蓝牙设备（6 秒）…")
        def worker():
            run_bt(["--timeout", "6", "scan", "on"], timeout=10)
            devs = list_devices()
            GLib.idle_add(self._after_scan, devs)
        threading.Thread(target=worker, daemon=True).start()

    def _after_scan(self, devs):
        self._scanning = False
        self.b_scan.set_sensitive(True)
        self.populate(devs)

    def refresh(self):
        def worker():
            ctrl = get_controller()
            pwr = is_powered() if ctrl else False
            devs = list_devices() if (ctrl and pwr) else []
            GLib.idle_add(self._apply_refresh, ctrl, pwr, devs)
        threading.Thread(target=worker, daemon=True).start()

    def _apply_refresh(self, ctrl, pwr, devs):
        if not ctrl:
            self._updating_sw = True
            self.sw.set_active(False); self.sw.set_sensitive(False)
            self._updating_sw = False
            self.b_scan.set_sensitive(False)
            self.l_sub.set_text("未检测到蓝牙控制器")
            self.show_message("蓝牙适配器未就绪", "WCN3998 蓝牙控制器尚未上线，请检查 /tmp/bt_init.log。")
            return
        self._updating_sw = True
        self.sw.set_sensitive(True); self.sw.set_active(pwr)
        self._updating_sw = False
        self.b_scan.set_sensitive(pwr)
        if not pwr:
            self.l_sub.set_text(f"WCN3998 BT 5.0 · {ctrl['mac']} · 已关闭")
            self.show_message("蓝牙已关闭", "打开右上角开关即可扫描并连接附近耳机、键盘等设备。")
            return
        self.l_sub.set_text(f"BT 5.0 · {ctrl['mac']} · {len(devs)} 个可见设备")
        self.populate(devs)

    def populate(self, devs):
        self.clear_list()
        if not devs:
            self.show_message("暂未发现可命名蓝牙设备", "点击「扫描附近设备」重试，确保目标设备处于配对模式。")
            return
        for item in devs:
            btn = Gtk.Button()
            btn.get_style_context().add_class("dev-row")
            if item["connected"]:
                btn.get_style_context().add_class("dev-row-active")
            row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=16)
            left = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
            ln = Gtk.Label(label=item["name"]); ln.get_style_context().add_class("dev"); ln.set_xalign(0)
            st = "已连接" if item["connected"] else ("已配对" if item["paired"] else "可连接")
            lm = Gtk.Label(label=f"{st}  ·  {item['mac']}")
            lm.get_style_context().add_class("active-tag" if item["connected"] else "meta")
            lm.set_xalign(0)
            left.pack_start(ln, False, False, 0); left.pack_start(lm, False, False, 0)
            row.pack_start(left, True, True, 0)
            btn.add(row)
            btn.connect("clicked", lambda _b, it=item: self.on_select_device(it))
            self.list_box.pack_start(btn, False, False, 0)
        self.list_box.show_all()

    def on_select_device(self, item):
        dlg = Gtk.Dialog(title=item["name"], transient_for=self.win, flags=Gtk.DialogFlags.MODAL)
        dlg.add_button("取消", Gtk.ResponseType.CANCEL)
        if item["connected"]:
            dlg.add_button("断开连接", 1)
        else:
            b_ok = dlg.add_button("连接", 2)
            b_ok.get_style_context().add_class("primary")
        if item["paired"]:
            dlg.add_button("取消配对", 3)
        lbl = Gtk.Label(label=f"{item['name']}\n{item['mac']}")
        lbl.set_margin_start(28); lbl.set_margin_end(28); lbl.set_margin_top(26); lbl.set_margin_bottom(24)
        dlg.get_content_area().add(lbl)
        dlg.show_all()
        resp = dlg.run()
        dlg.destroy()
        if resp not in (1, 2, 3):
            return
        mac = item["mac"]
        self.l_sub.set_text("正在处理连接请求…")
        def worker():
            if resp == 1:
                run_bt(["disconnect", mac], timeout=10)
            elif resp == 2:
                if not item["paired"]:
                    run_bt(["pair", mac], timeout=15)
                    run_bt(["trust", mac], timeout=8)
                run_bt(["connect", mac], timeout=15)
            elif resp == 3:
                run_bt(["remove", mac], timeout=10)
            GLib.idle_add(self.refresh)
        threading.Thread(target=worker, daemon=True).start()


if __name__ == "__main__":
    if ensure_single_instance():
        BtApp()
        Gtk.main()
