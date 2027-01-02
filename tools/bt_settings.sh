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
from gi.repository import Gdk, Gio, GLib, Gtk

PID_FILE = "/run/m1973_bt_ui.pid"
AGENT_PATH = "/org/m1973/bt_agent"
AGENT_XML = """
<node>
  <interface name='org.bluez.Agent1'>
    <method name='Release'/>
    <method name='RequestPinCode'>
      <arg type='o' name='device' direction='in'/>
      <arg type='s' name='pincode' direction='out'/>
    </method>
    <method name='DisplayPinCode'>
      <arg type='o' name='device' direction='in'/>
      <arg type='s' name='pincode' direction='in'/>
    </method>
    <method name='RequestPasskey'>
      <arg type='o' name='device' direction='in'/>
      <arg type='u' name='passkey' direction='out'/>
    </method>
    <method name='DisplayPasskey'>
      <arg type='o' name='device' direction='in'/>
      <arg type='u' name='passkey' direction='in'/>
      <arg type='q' name='entered' direction='in'/>
    </method>
    <method name='RequestConfirmation'>
      <arg type='o' name='device' direction='in'/>
      <arg type='u' name='passkey' direction='in'/>
    </method>
    <method name='AuthorizeService'>
      <arg type='o' name='device' direction='in'/>
      <arg type='s' name='uuid' direction='in'/>
    </method>
    <method name='Cancel'/>
  </interface>
</node>
"""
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
entry {
    background-color: #121216; border: 1px solid #2E2E38; border-radius: 16px;
    color: #ECEBE6; padding: 14px 18px; font-size: 28px; min-height: 54px;
}
entry:focus { border-color: #C84B31; }
label.pin-big { color: #ECEBE6; font-family: "DejaVu Sans Mono", monospace; font-size: 48px; font-weight: 700; letter-spacing: 6px; }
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


def persist_bt():
    if os.path.exists("/usr/local/bin/m1973-persist-save"):
        try:
            subprocess.Popen(
                ["/usr/local/bin/m1973-persist-save", "bluetooth"],
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
        except OSError:
            pass


def format_bt_error(action, rc, out, err):
    raw = f"{err}\n{out}".strip()
    clean = re.sub(r"\x1b\[[0-9;]*[A-Za-z]", "", raw)
    low = clean.lower()
    if "br-connection-profile-unavailable" in low:
        return f"{action}失败：音频配置文件不可用（请确认 PipeWire/WirePlumber 已运行）"
    lines = [ln.strip() for ln in clean.splitlines() if ln.strip()]
    pick = ""
    for ln in reversed(lines):
        ll = ln.lower()
        if any(k in ll for k in ("failed", "error", "not available", "denied", "timeout", "canceled", "rejected")):
            pick = ln
            break
    if not pick and lines:
        pick = lines[-1]
    if pick:
        return f"{action}失败 (rc={rc})：{pick[:110]}"
    return f"{action}失败 (rc={rc})"


def dev_path_to_mac(dev_path):
    m = re.search(r"dev_([0-9A-Fa-f_]{17})", dev_path or "")
    if m:
        return m.group(1).replace("_", ":").upper()
    return dev_path or "蓝牙设备"


def get_device_info(mac):
    rc, out, _ = run_bt(["info", mac], timeout=4)
    if rc != 0 or not out:
        return "蓝牙设备", False
    trusted = "Trusted: yes" in out
    low = out.lower()
    if any(k in low for k in (
        "audio-headset", "audio-headphones", "audio-speakers", "audio-card",
        "0000110b-", "0000110e-", "0000111e-", "00001108-", "audio sink", "handsfree",
    )):
        kind = "音频"
    elif any(k in low for k in ("input-keyboard", "input-mouse", "input-tablet", "00001124-", "00001812-")):
        kind = "键盘/鼠标"
    elif any(k in low for k in ("input-gaming", "gamepad", "joystick")):
        kind = "手柄"
    else:
        kind = "蓝牙设备"
    return kind, trusted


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
            "kind": "蓝牙设备",
            "trusted": False,
        })
    items.sort(key=lambda x: (not x["connected"], not x["paired"], x["name"].lower()))
    for idx, item in enumerate(items):
        if item["connected"] or item["paired"] or idx < 16:
            kind, trusted = get_device_info(item["mac"])
            item["kind"] = kind
            item["trusted"] = trusted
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
        self._ctrl_mac = None
        self._dbus_conn = None
        self._agent_reg_id = 0
        self._agent_registered = False
        self._agent_dlg = None
        self._agent_inv = None
        self._register_bt_agent()
        self.refresh()
        self.win.show_all()

    def _register_bt_agent(self):
        if self._agent_registered:
            return
        try:
            conn = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
            self._dbus_conn = conn
            node_info = Gio.DBusNodeInfo.new_for_xml(AGENT_XML)
            iface_info = node_info.lookup_interface("org.bluez.Agent1")
            if self._agent_reg_id == 0:
                self._agent_reg_id = conn.register_object(
                    AGENT_PATH, iface_info, self._on_agent_call, None, None
                )
            conn.call_sync(
                "org.bluez", "/org/bluez", "org.bluez.AgentManager1", "RegisterAgent",
                GLib.Variant("(os)", (AGENT_PATH, "KeyboardDisplay")),
                None, Gio.DBusCallFlags.NONE, 3000, None,
            )
            conn.call_sync(
                "org.bluez", "/org/bluez", "org.bluez.AgentManager1", "RequestDefaultAgent",
                GLib.Variant("(o)", (AGENT_PATH,)),
                None, Gio.DBusCallFlags.NONE, 3000, None,
            )
            self._agent_registered = True
        except Exception as e:
            print(f"[bt-ui] agent register skipped: {e}", flush=True)

    def _unregister_bt_agent(self):
        if self._dbus_conn is None:
            return
        try:
            if self._agent_registered:
                self._dbus_conn.call_sync(
                    "org.bluez", "/org/bluez", "org.bluez.AgentManager1", "UnregisterAgent",
                    GLib.Variant("(o)", (AGENT_PATH,)),
                    None, Gio.DBusCallFlags.NONE, 1500, None,
                )
        except Exception:
            pass
        try:
            if self._agent_reg_id:
                self._dbus_conn.unregister_object(self._agent_reg_id)
                self._agent_reg_id = 0
        except Exception:
            pass
        self._agent_registered = False

    def _close_agent_dialog(self, cancel_pending=False):
        inv = self._agent_inv
        self._agent_inv = None
        dlg = self._agent_dlg
        self._agent_dlg = None
        if dlg is not None:
            try:
                dlg.destroy()
            except Exception:
                pass
        if cancel_pending and inv is not None:
            try:
                inv.return_dbus_error("org.bluez.Error.Canceled", "Canceled")
            except Exception:
                pass

    def _on_agent_call(self, _conn, _sender, _path, _iface, method, params, invocation):
        # Gio dispatches registered object handlers on the GTK main loop, so we present
        # dialogs asynchronously and complete `invocation` in the response callback
        # (never blocking the main loop with Event.wait(), which would deadlock GTK).
        if method == "Release":
            self._close_agent_dialog(cancel_pending=True)
            invocation.return_value(None)
            return
        if method == "Cancel":
            GLib.idle_add(lambda: (self._close_agent_dialog(cancel_pending=True), False)[1])
            invocation.return_value(None)
            return

        vals = params.unpack()
        mac = dev_path_to_mac(vals[0]) if vals else "蓝牙设备"

        if method in ("DisplayPinCode", "DisplayPasskey"):
            code = str(vals[1]) if method == "DisplayPinCode" else f"{int(vals[1]):06d}"
            invocation.return_value(None)
            GLib.idle_add(self._show_display_code, mac, code)
            return

        if method == "RequestConfirmation":
            passkey = f"{int(vals[1]):06d}"
            GLib.idle_add(self._show_confirm_dialog, mac, f"请核对配对码是否与设备 {mac} 一致：", passkey, invocation)
            return

        if method == "AuthorizeService":
            uuid = str(vals[1])
            GLib.idle_add(self._show_confirm_dialog, mac, f"允许设备 {mac} 使用蓝牙服务？\n{uuid}", None, invocation)
            return

        if method in ("RequestPinCode", "RequestPasskey"):
            is_passkey = (method == "RequestPasskey")
            GLib.idle_add(self._show_entry_dialog, mac, is_passkey, invocation)
            return

        invocation.return_dbus_error("org.bluez.Error.Rejected", f"Unsupported method {method}")

    def _show_display_code(self, mac, code):
        self._close_agent_dialog(cancel_pending=False)
        dlg = Gtk.Dialog(title="蓝牙配对码", transient_for=self.win, flags=0)
        dlg.add_button("关闭", Gtk.ResponseType.CLOSE)
        box = dlg.get_content_area()
        box.set_spacing(14)
        box.set_margin_start(28); box.set_margin_end(28); box.set_margin_top(22); box.set_margin_bottom(18)
        lt = Gtk.Label(label=f"请在设备 {mac} 上输入：")
        lt.get_style_context().add_class("meta"); lt.set_line_wrap(True)
        lc = Gtk.Label(label=code)
        lc.get_style_context().add_class("pin-big")
        box.pack_start(lt, False, False, 0); box.pack_start(lc, False, False, 6)
        dlg.connect("response", lambda *_a: self._close_agent_dialog(cancel_pending=False))
        self._agent_dlg = dlg
        dlg.show_all()
        return False

    def _show_confirm_dialog(self, mac, prompt_text, passkey, invocation):
        self._close_agent_dialog(cancel_pending=True)
        answered = [False]
        dlg = Gtk.Dialog(title="配对确认", transient_for=self.win, flags=0)
        dlg.add_button("拒绝", Gtk.ResponseType.CANCEL)
        b_ok = dlg.add_button("确认配对", Gtk.ResponseType.OK)
        b_ok.get_style_context().add_class("primary")
        box = dlg.get_content_area()
        box.set_spacing(14)
        box.set_margin_start(28); box.set_margin_end(28); box.set_margin_top(22); box.set_margin_bottom(18)
        lt = Gtk.Label(label=prompt_text)
        lt.get_style_context().add_class("meta"); lt.set_line_wrap(True); lt.set_xalign(0)
        box.pack_start(lt, False, False, 0)
        if passkey is not None:
            lc = Gtk.Label(label=passkey)
            lc.get_style_context().add_class("pin-big")
            box.pack_start(lc, False, False, 6)

        def on_resp(_d, resp):
            if answered[0]:
                return
            answered[0] = True
            self._agent_inv = None
            self._agent_dlg = None
            try:
                _d.destroy()
            except Exception:
                pass
            if resp == Gtk.ResponseType.OK:
                invocation.return_value(None)
            else:
                invocation.return_dbus_error("org.bluez.Error.Rejected", "Rejected by user")

        dlg.connect("response", on_resp)
        self._agent_dlg = dlg
        self._agent_inv = invocation
        dlg.show_all()
        return False

    def _show_entry_dialog(self, mac, is_passkey, invocation):
        self._close_agent_dialog(cancel_pending=True)
        answered = [False]
        title = "输入配对数字" if is_passkey else "输入配对 PIN 码"
        dlg = Gtk.Dialog(title=title, transient_for=self.win, flags=0)
        dlg.add_button("取消", Gtk.ResponseType.CANCEL)
        b_ok = dlg.add_button("确定", Gtk.ResponseType.OK)
        b_ok.get_style_context().add_class("primary")
        box = dlg.get_content_area()
        box.set_spacing(14)
        box.set_margin_start(28); box.set_margin_end(28); box.set_margin_top(22); box.set_margin_bottom(18)
        lt = Gtk.Label(label=f"请输入设备 {mac} 的{'6 位数字配对码' if is_passkey else 'PIN 码'}：")
        lt.get_style_context().add_class("meta"); lt.set_line_wrap(True); lt.set_xalign(0)
        ent = Gtk.Entry()
        ent.set_placeholder_text("000000" if is_passkey else "PIN")
        ent.set_activates_default(True)
        box.pack_start(lt, False, False, 0); box.pack_start(ent, False, False, 0)
        dlg.set_default_response(Gtk.ResponseType.OK)

        def on_resp(_d, resp):
            if answered[0]:
                return
            answered[0] = True
            txt = ent.get_text().strip()
            self._agent_inv = None
            self._agent_dlg = None
            try:
                _d.destroy()
            except Exception:
                pass
            if resp == Gtk.ResponseType.OK and txt:
                if is_passkey:
                    try:
                        invocation.return_value(GLib.Variant("(u)", (int(txt),)))
                    except ValueError:
                        invocation.return_dbus_error("org.bluez.Error.Rejected", "Invalid numeric passkey")
                else:
                    invocation.return_value(GLib.Variant("(s)", (txt,)))
            else:
                invocation.return_dbus_error("org.bluez.Error.Rejected", "Rejected by user")

        dlg.connect("response", on_resp)
        self._agent_dlg = dlg
        self._agent_inv = invocation
        dlg.show_all()
        ent.grab_focus()
        return False

    def on_destroy(self, *_):
        self._close_agent_dialog(cancel_pending=True)
        self._unregister_bt_agent()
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
        if self._ctrl_mac:
            self.l_sub.set_text(f"BT 5.0 · {self._ctrl_mac} · {len(devs)} 个可见设备")
        else:
            self.l_sub.set_text(f"扫描完成 · {len(devs)} 个可见设备")
        self.populate(devs)

    def refresh(self, status_msg=None):
        def worker():
            ctrl = get_controller()
            pwr = is_powered() if ctrl else False
            devs = list_devices() if (ctrl and pwr) else []
            GLib.idle_add(self._apply_refresh, ctrl, pwr, devs, status_msg)
        threading.Thread(target=worker, daemon=True).start()

    def _apply_refresh(self, ctrl, pwr, devs, status_msg=None):
        if not ctrl:
            self._ctrl_mac = None
            self._updating_sw = True
            self.sw.set_active(False); self.sw.set_sensitive(False)
            self._updating_sw = False
            self.b_scan.set_sensitive(False)
            self.l_sub.set_text(status_msg or "未检测到蓝牙控制器")
            self.show_message("蓝牙适配器未就绪", "WCN3998 蓝牙控制器尚未上线，请检查 /tmp/bt_init.log。")
            return
        self._ctrl_mac = ctrl["mac"]
        if not self._agent_registered:
            self._register_bt_agent()
        self._updating_sw = True
        self.sw.set_sensitive(True); self.sw.set_active(pwr)
        self._updating_sw = False
        self.b_scan.set_sensitive(pwr)
        if not pwr:
            self.l_sub.set_text(status_msg or f"WCN3998 BT 5.0 · {ctrl['mac']} · 已关闭")
            self.show_message("蓝牙已关闭", "打开右上角开关即可扫描并连接附近耳机、键盘等设备。")
            return
        self.l_sub.set_text(status_msg or f"BT 5.0 · {ctrl['mac']} · {len(devs)} 个可见设备")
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
            tags = [item.get("kind", "蓝牙设备")]
            tags.append("已连接" if item["connected"] else ("已配对" if item["paired"] else "可连接"))
            if item.get("trusted"):
                tags.append("已信任")
            tags.append(item["mac"])
            lm = Gtk.Label(label=" · ".join(tags))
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
        lbl = Gtk.Label(label=f"{item['name']}\n{item.get('kind', '蓝牙设备')} · {item['mac']}")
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
            status_msg = None
            if resp == 1:
                rc, out, err = run_bt(["disconnect", mac], timeout=12)
                if rc != 0:
                    status_msg = format_bt_error("断开", rc, out, err)
            elif resp == 2:
                should_persist = False
                if not item["paired"]:
                    rc_p, out_p, err_p = run_bt(["pair", mac], timeout=45)
                    if rc_p != 0 and "already exists" not in f"{out_p} {err_p}".lower():
                        status_msg = format_bt_error("配对", rc_p, out_p, err_p)
                        GLib.idle_add(self.refresh, status_msg)
                        return
                    should_persist = True
                rc_t, out_t, err_t = run_bt(["trust", mac], timeout=8)
                if rc_t == 0:
                    should_persist = True
                elif status_msg is None:
                    status_msg = format_bt_error("信任", rc_t, out_t, err_t)
                if should_persist:
                    persist_bt()
                rc_c, out_c, err_c = run_bt(["connect", mac], timeout=25)
                if rc_c != 0:
                    status_msg = format_bt_error("连接", rc_c, out_c, err_c)
            elif resp == 3:
                rc_r, out_r, err_r = run_bt(["remove", mac], timeout=10)
                if rc_r == 0:
                    persist_bt()
                else:
                    status_msg = format_bt_error("取消配对", rc_r, out_r, err_r)
            GLib.idle_add(self.refresh, status_msg)
        threading.Thread(target=worker, daemon=True).start()


if __name__ == "__main__":
    if ensure_single_instance():
        BtApp()
        Gtk.main()
