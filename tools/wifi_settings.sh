#!/usr/bin/env python3
"""
Flyme-inspired OLED Wi-Fi Control Panel for Meizu 16s Pro (m1973).
- Auto-scans real 2.4 / 5 GHz networks via nmcli (no buggy GTK ComboBox dropdowns).
- Crisp Cairo vector signal arcs, single-instance lock, band/rate badges, forget saved network.
"""
import math
import os
import subprocess
import threading

os.environ.setdefault("DISPLAY", ":0")
os.environ.setdefault("HOME", "/root")
os.environ.setdefault("XDG_RUNTIME_DIR", "/tmp/runtime-root")
os.environ.setdefault("LANG", "zh_CN.UTF-8")
os.environ.setdefault("LC_ALL", "zh_CN.UTF-8")

import cairo
import gi
gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, GLib, Gtk

PID_FILE = "/run/m1973_wifi_ui.pid"
CSS = b"""
window { background-color: #0C0C0E; color: #ECEBE6; }
label.title { color: #ECEBE6; font-family: "Noto Sans CJK SC", sans-serif; font-size: 36px; font-weight: 600; }
label.sub { color: #84837E; font-family: "Noto Sans CJK SC", sans-serif; font-size: 21px; }
label.ssid { color: #ECEBE6; font-family: "Noto Sans CJK SC", sans-serif; font-size: 27px; font-weight: 600; }
label.meta { color: #9A9994; font-family: "Noto Sans CJK SC", sans-serif; font-size: 20px; }
label.active-tag { color: #7FA886; font-family: "Noto Sans CJK SC", sans-serif; font-size: 21px; font-weight: 600; }
button {
    background-color: #16161A; background-image: none; border: 1px solid #26262E;
    border-radius: 18px; color: #ECEBE6; padding: 14px 22px; min-height: 54px;
    font-family: "Noto Sans CJK SC", sans-serif; font-size: 24px; font-weight: 600;
    box-shadow: none; text-shadow: none;
}
button:hover, button:active { background-color: #23232A; border-color: #3A3A44; }
button.primary { background-color: #C84B31; border-color: #D95B40; color: #FFFFFF; }
button.net-row { border-radius: 20px; padding: 16px 20px; background-color: #131317; }
button.net-row-active { background-color: #161F18; border-color: #3B5A42; }
entry {
    background-color: #121216; border: 1px solid #2E2E38; border-radius: 16px;
    color: #ECEBE6; padding: 14px 18px; font-size: 28px; min-height: 56px;
}
entry:focus { border-color: #C84B31; }
"""


def ensure_single_instance():
    if os.path.exists(PID_FILE):
        try:
            old_pid = int(open(PID_FILE).read().strip())
            if old_pid != os.getpid() and os.path.exists(f"/proc/{old_pid}"):
                subprocess.run(["xdotool", "search", "--name", "Wi-Fi 与网络设置", "windowactivate"],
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


def wifi_ifaces():
    out = []
    try:
        for nm in os.listdir("/sys/class/net"):
            if nm.startswith(("wl", "wlan")):
                out.append(nm)
    except OSError:
        pass
    return sorted(out)


def run_cmd(args, timeout=15):
    try:
        p = subprocess.run(args, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=timeout)
        return p.returncode, (p.stdout or "").strip(), (p.stderr or "").strip()
    except Exception as e:
        return 1, "", str(e)


def split_terse(line):
    parts, buf, esc = [], [], False
    for ch in line:
        if esc:
            buf.append(ch); esc = False
        elif ch == "\\":
            esc = True
        elif ch == ":":
            parts.append("".join(buf)); buf = []
        else:
            buf.append(ch)
    parts.append("".join(buf))
    return parts


def parse_nmcli_wifi(rescan=False):
    args = ["nmcli", "-t", "-e", "yes", "-f", "IN-USE,SSID,SIGNAL,FREQ,SECURITY", "dev", "wifi", "list"]
    if rescan:
        args += ["--rescan", "yes"]
    rc, out, err = run_cmd(args, timeout=18)
    if rc != 0:
        return [], err or "扫描失败"
    rc_s, out_s, _ = run_cmd(["nmcli", "-t", "-f", "NAME,TYPE", "con", "show"], timeout=5)
    saved = set()
    if rc_s == 0:
        for ln in out_s.splitlines():
            ps = split_terse(ln)
            if len(ps) >= 2 and "wireless" in ps[1]:
                saved.add(ps[0])
    nets = {}
    for line in out.splitlines():
        parts = split_terse(line)
        if len(parts) < 5:
            continue
        in_use = parts[0].strip() == "*"
        ssid = parts[1].strip()
        if not ssid:
            continue
        try:
            sig = int(parts[2].strip())
        except ValueError:
            sig = 0
        freq = parts[3].strip()
        band = "5G" if freq.startswith("5") else ("2.4G" if freq.startswith("2") else "")
        sec = parts[4].strip() or "开放"
        prev = nets.get(ssid)
        if prev is None or in_use or sig > prev["signal"]:
            nets[ssid] = {
                "in_use": in_use,
                "ssid": ssid,
                "signal": sig,
                "band": band,
                "sec": sec,
                "saved": ssid in saved,
            }
    items = sorted(nets.values(), key=lambda x: (not x["in_use"], not x["saved"], -x["signal"], x["ssid"].lower()))
    return items, ""


def wifi_ip(iface):
    rc, out, _ = run_cmd(["ip", "-4", "addr", "show", "dev", iface], timeout=4)
    if rc == 0:
        for ln in out.splitlines():
            ln = ln.strip()
            if ln.startswith("inet "):
                return ln.split()[1].split("/")[0]
    return ""


def wifi_radio_on():
    rc, out, _ = run_cmd(["nmcli", "radio", "wifi"], timeout=4)
    return rc == 0 and "enabled" in out.lower()


def persist_wifi():
    if os.path.exists("/usr/local/bin/m1973-persist-save"):
        try:
            subprocess.Popen(
                ["/usr/local/bin/m1973-persist-save", "wifi"],
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
        except OSError:
            pass


def make_signal_icon(sig, active=False):
    da = Gtk.DrawingArea()
    da.set_size_request(44, 38)
    level = 3 if sig >= 70 else (2 if sig >= 40 else (1 if sig > 0 else 0))

    def on_draw(_w, cr):
        cr.set_antialias(cairo.ANTIALIAS_BEST)
        cx, cy = 22.0, 31.0
        on_col = (0.498, 0.659, 0.525) if active else (0.925, 0.922, 0.902)
        off_col = (0.24, 0.24, 0.27)
        cr.set_line_width(3.2)
        cr.set_line_cap(cairo.LINE_CAP_ROUND)
        for idx, rad in enumerate((9.5, 16.5, 23.5)):
            cr.set_source_rgb(*(on_col if level > idx else off_col))
            cr.new_sub_path()
            cr.arc(cx, cy, rad, math.radians(225), math.radians(315))
            cr.stroke()
        cr.set_source_rgb(*(on_col if level > 0 else off_col))
        cr.arc(cx, cy - 1.5, 2.4, 0, 2 * math.pi)
        cr.fill()
        return False

    da.connect("draw", on_draw)
    return da


class WifiApp:
    def __init__(self):
        prov = Gtk.CssProvider()
        prov.load_from_data(CSS)
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(), prov, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
        )
        scr = Gdk.Screen.get_default()
        sw = scr.get_width() if scr else 1080
        sh = scr.get_height() if scr else 2232
        self.win = Gtk.Window(title="Wi-Fi 与网络设置")
        self.win.set_default_size(min(980, max(640, sw - 96)), min(1320, max(560, sh - 260)))
        self.win.set_position(Gtk.WindowPosition.CENTER)
        self.win.connect("destroy", self.on_destroy)

        self.root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=18)
        self.root.set_margin_start(30); self.root.set_margin_end(30)
        self.root.set_margin_top(28); self.root.set_margin_bottom(26)
        self.win.add(self.root)

        hdr = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=14)
        titles = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        self.l_title = Gtk.Label(label="Wi-Fi 网络"); self.l_title.get_style_context().add_class("title"); self.l_title.set_xalign(0)
        self.l_sub = Gtk.Label(label="正在检测无线网卡…"); self.l_sub.get_style_context().add_class("sub"); self.l_sub.set_xalign(0)
        titles.pack_start(self.l_title, False, False, 0); titles.pack_start(self.l_sub, False, False, 0)
        hdr.pack_start(titles, True, True, 0)

        self.sw = Gtk.Switch()
        self.sw.set_valign(Gtk.Align.CENTER)
        self.sw.connect("state-set", self.on_toggle_radio)
        hdr.pack_end(self.sw, False, False, 0)
        self.root.pack_start(hdr, False, False, 0)

        btn_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        self.b_scan = Gtk.Button(label="重新扫描")
        self.b_scan.connect("clicked", lambda *_: self.refresh(rescan=True))
        b_adv = Gtk.Button(label="高级网络")
        b_adv.connect("clicked", lambda *_: subprocess.Popen(["nm-connection-editor"]))
        b_close = Gtk.Button(label="关闭")
        b_close.connect("clicked", self.on_destroy)
        btn_row.pack_start(self.b_scan, False, False, 0)
        btn_row.pack_start(b_adv, False, False, 0)
        btn_row.pack_end(b_close, False, False, 0)
        self.root.pack_start(btn_row, False, False, 0)

        self.scroll = Gtk.ScrolledWindow()
        self.scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        self.list_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        self.scroll.add(self.list_box)
        self.root.pack_start(self.scroll, True, True, 0)

        self._updating_sw = False
        self.refresh(rescan=False)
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
        lt = Gtk.Label(label=title); lt.get_style_context().add_class("ssid"); lt.set_xalign(0)
        lb = Gtk.Label(label=body); lb.get_style_context().add_class("meta"); lb.set_line_wrap(True); lb.set_xalign(0)
        box.pack_start(lt, False, False, 0); box.pack_start(lb, False, False, 0)
        self.list_box.pack_start(box, False, False, 0)
        self.list_box.show_all()

    def on_toggle_radio(self, _sw, state):
        if self._updating_sw:
            return False
        if not wifi_ifaces():
            return True
        run_cmd(["nmcli", "radio", "wifi", "on" if state else "off"], timeout=6)
        GLib.timeout_add(600, lambda: (self.refresh(rescan=state), False)[1])
        return False

    def refresh(self, rescan=False):
        ifaces = wifi_ifaces()
        if not ifaces:
            self._updating_sw = True
            self.sw.set_active(False); self.sw.set_sensitive(False)
            self._updating_sw = False
            self.l_sub.set_text("USB 调试网络 172.16.42.1 在线 · 未检测到 wlan 接口")
            self.show_message(
                "Wi-Fi 硬件未上线（WCN3998）",
                "当前内核尚未注册 wlan 无线网卡接口（依赖 remoteproc0 + ath10k_snoc 与 stock board.bin）。\n"
                "请检查 /tmp/wifi_init.log，待驱动就绪后点击「重新扫描」即可自动发现热点。",
            )
            return

        iface = ifaces[0]
        on = wifi_radio_on()
        self._updating_sw = True
        self.sw.set_sensitive(True); self.sw.set_active(on)
        self._updating_sw = False
        if not on:
            self.l_sub.set_text(f"{iface} · 已关闭")
            self.show_message("Wi-Fi 已关闭", "打开右上角开关即可自动扫描周围网络。")
            return

        ip = wifi_ip(iface)
        self.l_sub.set_text(f"{iface} · {ip}" if ip else f"{iface} · 正在扫描…")
        self.b_scan.set_sensitive(False)

        def worker():
            nets, err = parse_nmcli_wifi(rescan=rescan)
            GLib.idle_add(self.populate, iface, nets, err)

        threading.Thread(target=worker, daemon=True).start()

    def populate(self, iface, nets, err):
        self.b_scan.set_sensitive(True)
        ip = wifi_ip(iface)
        self.l_sub.set_text(f"{iface} · IP {ip}" if ip else f"{iface} · 发现 {len(nets)} 个网络")
        if err and not nets:
            self.show_message("扫描失败", err)
            return
        if not nets:
            self.show_message("暂未发现 Wi-Fi 热点", "请点击「重新扫描」重试，或靠近路由器。")
            return

        self.clear_list()
        for item in nets:
            btn = Gtk.Button()
            btn.get_style_context().add_class("net-row")
            if item["in_use"]:
                btn.get_style_context().add_class("net-row-active")
            row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=16)
            left = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
            ls = Gtk.Label(label=item["ssid"]); ls.get_style_context().add_class("ssid"); ls.set_xalign(0)
            tags = []
            if item["in_use"]:
                tags.append("已连接")
            elif item["saved"]:
                tags.append("已保存")
            if item["band"]:
                tags.append(item["band"])
            tags.append(item["sec"])
            tags.append(f"信号 {item['signal']}%")
            lm = Gtk.Label(label=" · ".join(tags))
            lm.get_style_context().add_class("active-tag" if item["in_use"] else "meta")
            lm.set_xalign(0)
            left.pack_start(ls, False, False, 0); left.pack_start(lm, False, False, 0)
            row.pack_start(left, True, True, 0)
            sig_icon = make_signal_icon(item["signal"], active=item["in_use"])
            sig_icon.set_valign(Gtk.Align.CENTER)
            row.pack_end(sig_icon, False, False, 0)
            btn.add(row)
            btn.connect("clicked", lambda _b, it=item: self.on_select_net(iface, it))
            self.list_box.pack_start(btn, False, False, 0)
        self.list_box.show_all()

    def on_select_net(self, iface, item):
        ssid = item["ssid"]
        if item["in_use"] or item["saved"]:
            dlg = Gtk.Dialog(title=ssid, transient_for=self.win, flags=Gtk.DialogFlags.MODAL)
            dlg.add_button("取消", Gtk.ResponseType.CANCEL)
            if item["saved"]:
                dlg.add_button("忘记网络", 3)
            if item["in_use"]:
                dlg.add_button("断开连接", 1)
                msg = f"当前已连接 {ssid}（{wifi_ip(iface) or '无 IP'}）"
            else:
                ok_b = dlg.add_button("连接", 2)
                ok_b.get_style_context().add_class("primary")
                msg = f"已保存「{ssid}」，是否直接连接？"
            lbl = Gtk.Label(label=msg)
            lbl.set_margin_start(28); lbl.set_margin_end(28); lbl.set_margin_top(26); lbl.set_margin_bottom(24)
            dlg.get_content_area().add(lbl)
            dlg.show_all()
            resp = dlg.run()
            dlg.destroy()
            if resp == 1:
                run_cmd(["nmcli", "dev", "disconnect", iface], timeout=8)
                self.refresh(rescan=False)
            elif resp == 2:
                self.connect_net(ssid, None, saved=True)
            elif resp == 3:
                rc, _out, _err = run_cmd(["nmcli", "con", "delete", ssid], timeout=8)
                if rc == 0:
                    persist_wifi()
                self.refresh(rescan=False)
            return

        if item["sec"] == "开放":
            self.connect_net(ssid, None)
            return

        dlg = Gtk.Dialog(title=f"连接 {ssid}", transient_for=self.win, flags=Gtk.DialogFlags.MODAL)
        dlg.add_button("取消", Gtk.ResponseType.CANCEL)
        ok_btn = dlg.add_button("连接", Gtk.ResponseType.OK)
        ok_btn.get_style_context().add_class("primary")
        box = dlg.get_content_area()
        box.set_spacing(14)
        box.set_margin_start(24); box.set_margin_end(24); box.set_margin_top(20); box.set_margin_bottom(16)
        lbl = Gtk.Label(label=f"请输入「{ssid}」的密码（{item['sec']}）：")
        lbl.set_xalign(0)
        ent = Gtk.Entry()
        ent.set_visibility(False)
        ent.set_placeholder_text("Wi-Fi 密码")
        ent.set_activates_default(True)
        box.pack_start(lbl, False, False, 0); box.pack_start(ent, False, False, 0)
        dlg.set_default_response(Gtk.ResponseType.OK)
        dlg.show_all()
        ent.grab_focus()
        resp = dlg.run()
        pwd = ent.get_text()
        dlg.destroy()
        if resp == Gtk.ResponseType.OK and pwd:
            self.connect_net(ssid, pwd)

    def connect_net(self, ssid, pwd, saved=False):
        self.l_sub.set_text(f"正在连接 {ssid}…")
        def worker():
            if saved:
                args = ["nmcli", "con", "up", ssid]
            else:
                args = ["nmcli", "dev", "wifi", "connect", ssid]
                if pwd:
                    args += ["password", pwd]
            rc, _out, err = run_cmd(args, timeout=25)
            GLib.idle_add(self.after_connect, ssid, rc, err)
        threading.Thread(target=worker, daemon=True).start()

    def after_connect(self, ssid, rc, err):
        if rc != 0:
            self.show_message(f"连接 {ssid} 失败", err or "请检查密码或驱动日志（/tmp/wifi_init.log）。")
        else:
            persist_wifi()
        self.refresh(rescan=False)


if __name__ == "__main__":
    if ensure_single_instance():
        WifiApp()
        Gtk.main()
