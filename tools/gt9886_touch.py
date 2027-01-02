#!/usr/bin/env python3
"""
Goodix GT9886 (Normandy) 10-finger Multi-Touch Protocol B + Gesture daemon
I2C_RDWR -> /dev/uinput for Meizu 16s Pro (m1973) on Mainline Linux 7.4.

Hardware verified on live m1973:
  Bus   : /dev/i2c-0 (qupv3_se17_i2c @ 0xc80000, 100 kHz PIO mode)
  Addr  : 0x5d
  Reset : GPIO 54 (held high by ts_reset_hog in DTS)
  Doze  : write 0xAA -> 0x30F0, poll 0x3100 == 0xBB
  PID   : 0x4535 ("9886"), VID: 0x453d (07 02 02 18)
  Event : 0x4100 -> [0]=event_status (0x80=ready), [1]=touch_num (low 4 bits),
                    then 8 bytes/point at +2: [0]=id, [1..2]=x LE16, [3..4]=y LE16, [5]=w
  Clear : write 0x00 -> 0x4100

Touch UX enhancements for 403 PPI (1080x2232) X11/XFCE4:
  1. Tap deadzone stabilization (20px) so human fingers never jitter off buttons/double-taps.
  2. Long-press (550ms within 24px) -> lifts touch & fires BTN_RIGHT context menu via virtual pointer.
  3. Two-finger quick tap (<280ms) -> fires BTN_RIGHT context menu at midpoint.
  4. Two-finger vertical/horizontal drag -> emits natural REL_WHEEL / REL_HWHEEL scroll events.
"""
import ctypes
import fcntl
import math
import os
import struct
import subprocess
import sys
import threading
import time

I2C_RDWR = 0x0707
I2C_M_RD = 0x0001

UI_SET_EVBIT = 0x40045564
UI_SET_KEYBIT = 0x40045565
UI_SET_RELBIT = 0x40045566
UI_SET_ABSBIT = 0x40045567
UI_SET_PROPBIT = 0x4004556e
INPUT_PROP_DIRECT = 0x01
UI_DEV_CREATE = 0x5501
UI_DEV_DESTROY = 0x5502

EV_SYN = 0x00
EV_KEY = 0x01
EV_REL = 0x02
EV_ABS = 0x03
SYN_REPORT = 0x00

BTN_LEFT = 0x110
BTN_RIGHT = 0x111
BTN_TOUCH = 0x14a
KEY_LEFTCTRL = 29

REL_HWHEEL = 0x06
REL_WHEEL = 0x08

ABS_X = 0x00
ABS_Y = 0x01
ABS_MT_SLOT = 0x2f
ABS_MT_TOUCH_MAJOR = 0x30
ABS_MT_POSITION_X = 0x35
ABS_MT_POSITION_Y = 0x36
ABS_MT_TRACKING_ID = 0x39

MAX_X = 1079
MAX_Y = 2231
MAX_SLOTS = 10
BYTES_PER_POINT = 8

# Gesture tuning (403 PPI ~ 16 px/mm)
TAP_DEADZONE_PX = 8.0
LONG_PRESS_DEADZONE_PX = 28.0
LONG_PRESS_SEC = 0.55
TWO_TAP_MAX_SEC = 0.28
TWO_TAP_MAX_MOVE_PX = 34.0
SCROLL_STEP_PX = 28.0
PINCH_STEP_PX = 56.0
KBD_RECT_FILE = "/tmp/m1973_kbd_rect"
ROT_RUN_FILE = "/run/m1973_rotation"
_ROT_CACHE = (0.0, "normal")


def get_rotation(now):
    global _ROT_CACHE
    ts, rot = _ROT_CACHE
    if now - ts >= 0.25:
        rot = "normal"
        try:
            with open(ROT_RUN_FILE, "r") as f:
                v = f.read().strip()
            if v in ("normal", "left", "right", "inverted"):
                rot = v
        except OSError:
            pass
        _ROT_CACHE = (now, rot)
    return rot


def map_rotation(rx, ry, rot):
    """Map raw GT9886 (0..1079, 0..2231) -> (uinput_x, uinput_y, logical_x, logical_y, sw, sh).

    Matches standard XRandR Coordinate Transformation Matrices:
      - left  (90° CCW): [0 -1 1; 1 0 0; 0 0 1]  -> (1 - ny, nx)
      - right (90° CW) : [0 1 0; -1 0 1; 0 0 1]  -> (ny, 1 - nx)
      - inverted (180°): [-1 0 1; 0 -1 1; 0 0 1] -> (1 - nx, 1 - ny)
    """
    if rot == "left":
        lx, ly = MAX_Y - ry, rx
        sw, sh = MAX_Y + 1, MAX_X + 1
        ux = int(round(lx * MAX_X / MAX_Y))
        uy = int(round(ly * MAX_Y / MAX_X))
        return max(0, min(MAX_X, ux)), max(0, min(MAX_Y, uy)), lx, ly, sw, sh
    if rot == "right":
        lx, ly = ry, MAX_X - rx
        sw, sh = MAX_Y + 1, MAX_X + 1
        ux = int(round(lx * MAX_X / MAX_Y))
        uy = int(round(ly * MAX_Y / MAX_X))
        return max(0, min(MAX_X, ux)), max(0, min(MAX_Y, uy)), lx, ly, sw, sh
    if rot == "inverted":
        lx, ly = MAX_X - rx, MAX_Y - ry
        return lx, ly, lx, ly, MAX_X + 1, MAX_Y + 1
    return rx, ry, rx, ry, MAX_X + 1, MAX_Y + 1


def emit_edge_gesture(kind):
    """Flyme-style non-intrusive edge gestures: back, control center, or show desktop."""
    try:
        if kind == "control":
            subprocess.Popen(["pkill", "-USR1", "-f", "/usr/local/bin/hw_buttons.py"],
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        elif kind == "back":
            env = {"DISPLAY": ":0", "HOME": "/root", "PATH": "/usr/local/bin:/usr/bin:/bin"}
            subprocess.Popen(["xdotool", "key", "alt+Left"], env=env,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        elif kind == "home":
            env = {"DISPLAY": ":0", "HOME": "/root", "PATH": "/usr/local/bin:/usr/bin:/bin"}
            subprocess.Popen(["xdotool", "key", "ctrl+alt+d"], env=env,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except OSError:
        pass

TOUCH_ADDR = 0x5d
REG_DOZE_CTRL = 0x30f0
REG_DOZE_STAT = 0x3100
DOZE_DISABLE = 0xaa
DOZE_CLOSED = 0xbb
REG_EVENT = 0x4100
REG_PID = 0x4535
REG_VID = 0x453d


class i2c_msg(ctypes.Structure):
    _fields_ = [
        ("addr", ctypes.c_uint16),
        ("flags", ctypes.c_uint16),
        ("len", ctypes.c_uint16),
        ("buf", ctypes.POINTER(ctypes.c_ubyte)),
    ]


class i2c_rdwr_ioctl_data(ctypes.Structure):
    _fields_ = [
        ("msgs", ctypes.POINTER(i2c_msg)),
        ("nmsgs", ctypes.c_uint32),
    ]


def i2c_read(fd, reg, length):
    w = (ctypes.c_ubyte * 2)((reg >> 8) & 0xff, reg & 0xff)
    r = (ctypes.c_ubyte * length)()
    msgs = (i2c_msg * 2)(
        i2c_msg(TOUCH_ADDR, 0, 2, w),
        i2c_msg(TOUCH_ADDR, I2C_M_RD, length, r),
    )
    fcntl.ioctl(fd, I2C_RDWR, i2c_rdwr_ioctl_data(msgs, 2))
    return bytes(r)


def i2c_write(fd, reg, data):
    buf = bytes([(reg >> 8) & 0xff, reg & 0xff]) + data
    w = (ctypes.c_ubyte * len(buf))(*buf)
    msgs = (i2c_msg * 1)(i2c_msg(TOUCH_ADDR, 0, len(buf), w))
    fcntl.ioctl(fd, I2C_RDWR, i2c_rdwr_ioctl_data(msgs, 1))


def disable_doze(fd):
    for _ in range(10):
        i2c_write(fd, REG_DOZE_CTRL, bytes([DOZE_DISABLE]))
        for _ in range(10):
            time.sleep(0.01)
            if i2c_read(fd, REG_DOZE_STAT, 1)[0] == DOZE_CLOSED:
                return True
    return False


def create_touch_uinput():
    ufd = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
    for ev in (EV_SYN, EV_KEY, EV_ABS):
        fcntl.ioctl(ufd, UI_SET_EVBIT, ev)
    fcntl.ioctl(ufd, UI_SET_KEYBIT, BTN_TOUCH)
    for abs_code in (ABS_X, ABS_Y, ABS_MT_SLOT, ABS_MT_TRACKING_ID,
                     ABS_MT_POSITION_X, ABS_MT_POSITION_Y, ABS_MT_TOUCH_MAJOR):
        fcntl.ioctl(ufd, UI_SET_ABSBIT, abs_code)
    fcntl.ioctl(ufd, UI_SET_PROPBIT, INPUT_PROP_DIRECT)

    absmax = [0] * 64
    absmax[ABS_X] = MAX_X
    absmax[ABS_Y] = MAX_Y
    absmax[ABS_MT_SLOT] = MAX_SLOTS - 1
    absmax[ABS_MT_TRACKING_ID] = 65535
    absmax[ABS_MT_POSITION_X] = MAX_X
    absmax[ABS_MT_POSITION_Y] = MAX_Y
    absmax[ABS_MT_TOUCH_MAJOR] = 255

    name = b"meizu-m1973-gt9886-mt".ljust(80, b"\x00")
    uidev = name + struct.pack("<HHHHI", 0x18, 0x0416, 0x9886, 3, 0)
    uidev += struct.pack("<64i", *absmax)
    uidev += struct.pack("<192i", *([0] * 192))
    os.write(ufd, uidev)
    fcntl.ioctl(ufd, UI_DEV_CREATE)
    return ufd


def create_pointer_uinput():
    """Paired direct-absolute pointer for right-click (long-press / 2-finger tap) & scroll."""
    pfd = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
    for ev in (EV_SYN, EV_KEY, EV_REL, EV_ABS):
        fcntl.ioctl(pfd, UI_SET_EVBIT, ev)
    fcntl.ioctl(pfd, UI_SET_KEYBIT, BTN_LEFT)
    fcntl.ioctl(pfd, UI_SET_KEYBIT, BTN_RIGHT)
    fcntl.ioctl(pfd, UI_SET_KEYBIT, KEY_LEFTCTRL)
    fcntl.ioctl(pfd, UI_SET_RELBIT, REL_WHEEL)
    fcntl.ioctl(pfd, UI_SET_RELBIT, REL_HWHEEL)
    fcntl.ioctl(pfd, UI_SET_ABSBIT, ABS_X)
    fcntl.ioctl(pfd, UI_SET_ABSBIT, ABS_Y)
    fcntl.ioctl(pfd, UI_SET_PROPBIT, INPUT_PROP_DIRECT)

    absmax = [0] * 64
    absmax[ABS_X] = MAX_X
    absmax[ABS_Y] = MAX_Y

    name = b"meizu-m1973-touch-gestures".ljust(80, b"\x00")
    uidev = name + struct.pack("<HHHHI", 0x06, 0x0416, 0x9887, 1, 0)
    uidev += struct.pack("<64i", *absmax)
    uidev += struct.pack("<192i", *([0] * 192))
    os.write(pfd, uidev)
    fcntl.ioctl(pfd, UI_DEV_CREATE)
    return pfd


def emit(fd, ev_type, code, value):
    os.write(fd, struct.pack("<qqHHi", 0, 0, ev_type, code, int(value)))


def emit_right_click(pfd, x, y):
    emit(pfd, EV_ABS, ABS_X, x)
    emit(pfd, EV_ABS, ABS_Y, y)
    emit(pfd, EV_SYN, SYN_REPORT, 0)
    time.sleep(0.012)
    emit(pfd, EV_KEY, BTN_RIGHT, 1)
    emit(pfd, EV_SYN, SYN_REPORT, 0)
    time.sleep(0.035)
    emit(pfd, EV_KEY, BTN_RIGHT, 0)
    emit(pfd, EV_SYN, SYN_REPORT, 0)


def emit_scroll(pfd, x, y, vsteps=0, hsteps=0):
    emit(pfd, EV_ABS, ABS_X, x)
    emit(pfd, EV_ABS, ABS_Y, y)
    if vsteps:
        emit(pfd, EV_REL, REL_WHEEL, vsteps)
    if hsteps:
        emit(pfd, EV_REL, REL_HWHEEL, hsteps)
    emit(pfd, EV_SYN, SYN_REPORT, 0)


_XDO_PROC = None


def emit_zoom(pfd, x, y, steps):
    """Universal X11 zoom via persistent `xdotool -` pipe (zero zombies, instant)."""
    global _XDO_PROC
    key = "ctrl+plus" if steps > 0 else "ctrl+minus"
    try:
        if _XDO_PROC is None or _XDO_PROC.poll() is not None:
            env = {"DISPLAY": ":0", "HOME": "/root", "PATH": "/usr/local/bin:/usr/bin:/bin"}
            _XDO_PROC = subprocess.Popen(
                ["xdotool", "-"], stdin=subprocess.PIPE,
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                env=env, text=True, bufsize=1,
            )
        _XDO_PROC.stdin.write(f"key {key}\n")
        _XDO_PROC.stdin.flush()
        print(f"[touch] pinch zoom {key} ({x},{y})", flush=True)
    except OSError as e:
        _XDO_PROC = None
        print(f"[touch] pinch zoom err: {e}", flush=True)


_KBD_RECT_CACHE = (0.0, None)


def point_in_kbd(x, y, now):
    """Never hijack long-press or pinch inside the active virtual keyboard!"""
    global _KBD_RECT_CACHE
    ts, rect = _KBD_RECT_CACHE
    if now - ts >= 0.03:
        rect = None
        try:
            with open(KBD_RECT_FILE, "r") as f:
                parts = f.read().split()
            if len(parts) == 4:
                rect = tuple(int(v) for v in parts)
        except OSError:
            rect = None
        _KBD_RECT_CACHE = (now, rect)
    if rect is None:
        return False
    x0, y0, x1, y1 = rect
    return x0 <= x <= x1 and y0 <= y <= y1


def maybe_show_kbd_for_terminal_tap(lx, ly, sw_log, sh_log):
    """Show virtual keyboard ONLY after an explicit clean tap inside the terminal body."""
    if os.path.exists(KBD_RECT_FILE):
        return
    if ly < 100 or ly > sh_log - 132:
        return

    def _check():
        try:
            time.sleep(0.06)
            if os.path.exists(KBD_RECT_FILE):
                return
            env = {"DISPLAY": ":0", "HOME": "/root", "PATH": "/usr/local/bin:/usr/bin:/bin"}
            wid = subprocess.check_output(
                ["xdotool", "getactivewindow"], text=True, stderr=subprocess.DEVNULL, env=env, timeout=1.0
            ).strip()
            if not wid:
                return
            cls = subprocess.check_output(
                ["xdotool", "getwindowclassname", wid], text=True, stderr=subprocess.DEVNULL, env=env, timeout=1.0
            ).strip().lower()
            if "xfce4-terminal" not in cls:
                return
            geom = subprocess.check_output(
                ["xdotool", "getwindowgeometry", "--shell", wid],
                text=True, stderr=subprocess.DEVNULL, env=env, timeout=1.0,
            )
            kv = {}
            for ln in geom.splitlines():
                if "=" in ln:
                    k, v = ln.split("=", 1)
                    kv[k.strip()] = int(v.strip())
            wx, wy, ww, wh = kv.get("X", 0), kv.get("Y", 0), kv.get("WIDTH", 0), kv.get("HEIGHT", 0)
            # Exclude 72px xfwm4 titlebar & borders so moving/closing terminal never pops keyboard
            if (wx + 8 <= lx <= wx + ww - 8) and (wy + 8 <= ly <= wy + wh - 8):
                # xdotool returns client-area Y (below titlebar) or frame Y depending on WM; check WM frame top too
                if wy < 100 and ly < 100:
                    return
                if not os.path.exists(KBD_RECT_FILE):
                    subprocess.call(
                        ["pkill", "-USR1", "-f", "/usr/local/bin/m1973_kbd.py"],
                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                    )
        except Exception:
            pass

    threading.Thread(target=_check, daemon=True).start()


def release_all_touch(ufd, active_slots):
    if not active_slots:
        return
    for fid in list(active_slots.keys()):
        emit(ufd, EV_ABS, ABS_MT_SLOT, fid)
        emit(ufd, EV_ABS, ABS_MT_TRACKING_ID, -1)
        del active_slots[fid]
    emit(ufd, EV_KEY, BTN_TOUCH, 0)
    emit(ufd, EV_SYN, SYN_REPORT, 0)


def main():
    debug = "--debug" in sys.argv
    ifd = os.open("/dev/i2c-0", os.O_RDWR)

    ok = disable_doze(ifd)
    pid = i2c_read(ifd, REG_PID, 4)
    vid = i2c_read(ifd, REG_VID, 4)
    print(f"GT9886-MT+Gestures doze_off={ok} PID={pid!r} VID={vid.hex(' ')}", flush=True)

    try:
        i2c_write(ifd, REG_EVENT, b"\x00")
    except OSError:
        pass

    ufd = create_touch_uinput()
    pfd = create_pointer_uinput()
    active_slots = {}   # slot_id -> tracking_id
    next_tid = 1

    # Single-finger tap anchor, long-press & Flyme edge-swipe state
    single_active = False
    single_start_t = 0.0
    anchor_x = 0
    anchor_y = 0
    anchor_lx = 0
    anchor_ly = 0
    edge_kind = None
    tap_locked = False
    lp_eligible = False
    long_press_fired = False
    suppressed_until_all_up = False

    # Two-finger gesture state
    two_active = False
    two_start_t = 0.0
    two_start_mid = (0.0, 0.0)
    two_last_mid = (0.0, 0.0)
    two_max_move = 0.0
    two_scrolled = False
    two_scroll_acc_y = 0.0
    two_scroll_acc_x = 0.0
    two_pinch_dist = 0.0
    two_start_dist = 0.0
    two_pinch_mode = False
    two_last_zoom_t = 0.0
    two_ever_more_than_two = False
    last_touch_t = 0.0

    def poll_sleep(ts):
        # 200 Hz while actively touching, 125 Hz when idle (snappy first-touch response!)
        return 0.005 if (ts - last_touch_t) < 0.45 else 0.008

    try:
        while True:
            now = time.monotonic()

            # Check long-press timer even while controller sends no new movement packet
            if (
                single_active
                and not two_active
                and not long_press_fired
                and not suppressed_until_all_up
                and lp_eligible
                and not point_in_kbd(anchor_lx, anchor_ly, now)
                and (now - single_start_t) >= LONG_PRESS_SEC
            ):
                long_press_fired = True
                suppressed_until_all_up = True
                if debug:
                    print(f"GESTURE long-press right-click ({anchor_x},{anchor_y})", flush=True)
                release_all_touch(ufd, active_slots)
                emit_right_click(pfd, anchor_x, anchor_y)

            try:
                hdr = i2c_read(ifd, REG_EVENT, 2)
            except OSError:
                time.sleep(0.01)
                continue

            if not (hdr[0] & 0x80):
                time.sleep(poll_sleep(now))
                continue

            cnt = hdr[1] & 0x0f
            if cnt > MAX_SLOTS:
                try:
                    i2c_write(ifd, REG_EVENT, b"\x00")
                except OSError:
                    pass
                continue

            cur = {}
            cur_log = {}
            rot = get_rotation(now)
            sw_log, sh_log = (MAX_Y + 1, MAX_X + 1) if rot in ("left", "right") else (MAX_X + 1, MAX_Y + 1)
            if cnt > 0:
                last_touch_t = now
                try:
                    data = i2c_read(ifd, REG_EVENT + 2, cnt * BYTES_PER_POINT)
                except OSError:
                    time.sleep(0.006)
                    continue
                for i in range(cnt):
                    off = i * BYTES_PER_POINT
                    fid = data[off]
                    if fid >= MAX_SLOTS:
                        continue
                    x = data[off + 1] | (data[off + 2] << 8)
                    y = data[off + 3] | (data[off + 4] << 8)
                    w = data[off + 5]
                    x = max(0, min(MAX_X, x))
                    y = max(0, min(MAX_Y, y))
                    ux, uy, lx, ly, sw_log, sh_log = map_rotation(x, y, rot)
                    cur[fid] = (ux, uy, max(1, min(255, w)))
                    cur_log[fid] = (lx, ly)

            n = len(cur)

            if n == 0:
                # Two-finger quick tap -> right-click
                if two_active and not two_scrolled and not two_ever_more_than_two:
                    if (now - two_start_t) <= TWO_TAP_MAX_SEC and two_max_move <= TWO_TAP_MAX_MOVE_PX:
                        mx, my = int(two_start_mid[0]), int(two_start_mid[1])
                        if debug:
                            print(f"GESTURE 2-finger tap right-click ({mx},{my})", flush=True)
                        emit_right_click(pfd, mx, my)
                elif (
                    single_active
                    and tap_locked
                    and not long_press_fired
                    and not suppressed_until_all_up
                    and not edge_kind
                    and not point_in_kbd(anchor_lx, anchor_ly, now)
                ):
                    rot_end = get_rotation(now)
                    sw_end, sh_end = (MAX_Y + 1, MAX_X + 1) if rot_end in ("left", "right") else (MAX_X + 1, MAX_Y + 1)
                    maybe_show_kbd_for_terminal_tap(anchor_lx, anchor_ly, sw_end, sh_end)
                single_active = False
                edge_kind = None
                tap_locked = False
                lp_eligible = False
                long_press_fired = False
                suppressed_until_all_up = False
                two_active = False
                two_scrolled = False
                two_ever_more_than_two = False
                release_all_touch(ufd, active_slots)
            elif n == 2 and not suppressed_until_all_up and not any(
                point_in_kbd(px, py, now) for px, py in cur_log.values()
            ):
                pts = list(cur.values())
                mid_x = (pts[0][0] + pts[1][0]) * 0.5
                mid_y = (pts[0][1] + pts[1][1]) * 0.5
                cur_dist = math.hypot(pts[1][0] - pts[0][0], pts[1][1] - pts[0][1])
                if not two_active:
                    two_active = True
                    single_active = False
                    two_start_t = now
                    two_start_mid = (mid_x, mid_y)
                    two_last_mid = (mid_x, mid_y)
                    two_max_move = 0.0
                    two_scrolled = False
                    two_pinch_mode = False
                    two_start_dist = cur_dist
                    two_pinch_dist = cur_dist
                    two_scroll_acc_y = 0.0
                    two_scroll_acc_x = 0.0
                    release_all_touch(ufd, active_slots)
                else:
                    dx = mid_x - two_last_mid[0]
                    dy = mid_y - two_last_mid[1]
                    two_last_mid = (mid_x, mid_y)
                    dist0 = math.hypot(mid_x - two_start_mid[0], mid_y - two_start_mid[1])
                    if dist0 > two_max_move:
                        two_max_move = dist0
                    total_dd = abs(cur_dist - two_start_dist)
                    ddist = cur_dist - two_pinch_dist
                    # Compare cumulative finger-spread vs centroid move (much cleaner than noisy per-frame dx/dy!)
                    if not two_pinch_mode and total_dd >= PINCH_STEP_PX and total_dd >= dist0 * 0.7:
                        two_pinch_mode = True
                    if two_pinch_mode:
                        if abs(ddist) >= PINCH_STEP_PX and (now - two_last_zoom_t) >= 0.12:
                            zsteps = 1 if ddist > 0 else -1
                            two_pinch_dist = cur_dist
                            two_last_zoom_t = now
                            two_scrolled = True
                            emit_zoom(pfd, int(mid_x), int(mid_y), zsteps)
                    else:
                        two_scroll_acc_y += dy
                        two_scroll_acc_x += dx
                        vsteps = 0
                        hsteps = 0
                        if abs(two_scroll_acc_y) >= SCROLL_STEP_PX:
                            # Natural scroll: drag fingers up -> scroll down (REL_WHEEL negative)
                            vsteps = int(two_scroll_acc_y / SCROLL_STEP_PX)
                            two_scroll_acc_y -= vsteps * SCROLL_STEP_PX
                            two_scrolled = True
                        if abs(two_scroll_acc_x) >= SCROLL_STEP_PX:
                            hsteps = -int(two_scroll_acc_x / SCROLL_STEP_PX)
                            two_scroll_acc_x += hsteps * SCROLL_STEP_PX
                            two_scrolled = True
                        if vsteps or hsteps:
                            if debug:
                                print(f"GESTURE 2-finger scroll v={vsteps} h={hsteps}", flush=True)
                            emit_scroll(pfd, int(mid_x), int(mid_y), vsteps, hsteps)
            elif suppressed_until_all_up or two_active:
                if n > 2:
                    two_ever_more_than_two = True
                # Keep suppressed until user lifts all fingers
            else:
                if n > 2:
                    two_ever_more_than_two = True
                    single_active = False
                elif n == 1:
                    fid = next(iter(cur.keys()))
                    rx, ry, rw = cur[fid]
                    lx, ly = cur_log[fid]
                    if not single_active:
                        single_active = True
                        single_start_t = now
                        anchor_x, anchor_y = rx, ry
                        anchor_lx, anchor_ly = lx, ly
                        tap_locked = True
                        lp_eligible = True
                        long_press_fired = False
                        edge_kind = None
                        if not point_in_kbd(lx, ly, now):
                            if ly <= 32 and lx >= sw_log * 0.55:
                                edge_kind = "top_control"
                            elif ly >= sh_log - 22 and sw_log * 0.25 <= lx <= sw_log * 0.75:
                                edge_kind = "bottom_home"
                            elif lx <= 26 and 120 <= ly <= sh_log - 160:
                                edge_kind = "left_back"
                            elif lx >= sw_log - 26 and 120 <= ly <= sh_log - 160:
                                edge_kind = "right_back"
                    else:
                        if edge_kind and (now - single_start_t) <= 0.45:
                            dx_l = lx - anchor_lx
                            dy_l = ly - anchor_ly
                            fired = None
                            if edge_kind == "top_control" and dy_l >= 130 and abs(dx_l) < 90:
                                fired = "control"
                            elif edge_kind == "bottom_home" and -dy_l >= 135 and abs(dx_l) < 90:
                                fired = "home"
                            elif edge_kind == "left_back" and dx_l >= 120 and abs(dy_l) < 75:
                                fired = "back"
                            elif edge_kind == "right_back" and -dx_l >= 120 and abs(dy_l) < 75:
                                fired = "back"
                            if fired:
                                if debug:
                                    print(f"GESTURE edge {edge_kind} -> {fired}", flush=True)
                                edge_kind = None
                                suppressed_until_all_up = True
                                release_all_touch(ufd, active_slots)
                                emit_edge_gesture(fired)
                                try:
                                    i2c_write(ifd, REG_EVENT, b"\x00")
                                except OSError:
                                    pass
                                time.sleep(poll_sleep(now))
                                continue
                        dist = math.hypot(rx - anchor_x, ry - anchor_y)
                        if tap_locked and dist <= TAP_DEADZONE_PX:
                            cur[fid] = (anchor_x, anchor_y, rw)
                        else:
                            tap_locked = False
                            if dist > LONG_PRESS_DEADZONE_PX:
                                lp_eligible = False

                # Emit normal MT Protocol B events (1 finger or 3+ fingers)
                for fid in list(active_slots.keys()):
                    if fid not in cur:
                        emit(ufd, EV_ABS, ABS_MT_SLOT, fid)
                        emit(ufd, EV_ABS, ABS_MT_TRACKING_ID, -1)
                        del active_slots[fid]

                first_fid = min(cur.keys())
                for fid, (x, y, w) in cur.items():
                    is_new = fid not in active_slots
                    emit(ufd, EV_ABS, ABS_MT_SLOT, fid)
                    if is_new:
                        active_slots[fid] = next_tid
                        next_tid = (next_tid % 60000) + 1
                        emit(ufd, EV_ABS, ABS_MT_TRACKING_ID, active_slots[fid])
                    emit(ufd, EV_ABS, ABS_MT_POSITION_X, x)
                    emit(ufd, EV_ABS, ABS_MT_POSITION_Y, y)
                    emit(ufd, EV_ABS, ABS_MT_TOUCH_MAJOR, w)

                fx, fy, _ = cur[first_fid]
                emit(ufd, EV_ABS, ABS_X, fx)
                emit(ufd, EV_ABS, ABS_Y, fy)
                emit(ufd, EV_KEY, BTN_TOUCH, 1)
                emit(ufd, EV_SYN, SYN_REPORT, 0)

                if debug:
                    pts = " ".join(f"id{k}:({v[0]},{v[1]})" for k, v in sorted(cur.items()))
                    print(f"MT cnt={len(cur)} {pts}", flush=True)

            try:
                i2c_write(ifd, REG_EVENT, b"\x00")
            except OSError:
                pass
            time.sleep(poll_sleep(now))
    finally:
        for fd in (ufd, pfd):
            try:
                fcntl.ioctl(fd, UI_DEV_DESTROY)
            except OSError:
                pass
            os.close(fd)
        os.close(ifd)


if __name__ == "__main__":
    main()
