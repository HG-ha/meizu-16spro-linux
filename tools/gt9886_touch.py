#!/usr/bin/env python3
"""
Goodix GT9886 (Normandy) 10-finger Multi-Touch Protocol B daemon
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
"""
import ctypes
import fcntl
import os
import struct
import sys
import time

I2C_RDWR = 0x0707
I2C_M_RD = 0x0001

UI_SET_EVBIT = 0x40045564
UI_SET_KEYBIT = 0x40045565
UI_SET_ABSBIT = 0x40045567
UI_SET_PROPBIT = 0x4004556e
INPUT_PROP_DIRECT = 0x01
UI_DEV_CREATE = 0x5501
UI_DEV_DESTROY = 0x5502

EV_SYN = 0x00
EV_KEY = 0x01
EV_ABS = 0x03
SYN_REPORT = 0x00
BTN_TOUCH = 0x14a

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


def create_uinput():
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
    uidev = name + struct.pack("<HHHHI", 0x18, 0x0416, 0x9886, 2, 0)
    uidev += struct.pack("<64i", *absmax)
    uidev += struct.pack("<192i", *([0] * 192))
    os.write(ufd, uidev)
    fcntl.ioctl(ufd, UI_DEV_CREATE)
    return ufd


def emit(ufd, ev_type, code, value):
    os.write(ufd, struct.pack("<qqHHi", 0, 0, ev_type, code, int(value)))


def main():
    debug = "--debug" in sys.argv
    ifd = os.open("/dev/i2c-0", os.O_RDWR)

    ok = disable_doze(ifd)
    pid = i2c_read(ifd, REG_PID, 4)
    vid = i2c_read(ifd, REG_VID, 4)
    print(f"GT9886-MT doze_off={ok} PID={pid!r} VID={vid.hex(' ')}", flush=True)

    try:
        i2c_write(ifd, REG_EVENT, b"\x00")
    except OSError:
        pass

    ufd = create_uinput()
    active_slots = {}   # slot_id -> tracking_id
    next_tid = 1

    try:
        while True:
            try:
                hdr = i2c_read(ifd, REG_EVENT, 2)
            except OSError:
                time.sleep(0.01)
                continue

            if not (hdr[0] & 0x80):
                time.sleep(0.006)
                continue

            cnt = hdr[1] & 0x0f
            if cnt > MAX_SLOTS:
                try:
                    i2c_write(ifd, REG_EVENT, b"\x00")
                except OSError:
                    pass
                continue

            cur = {}
            if cnt > 0:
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
                    if 0 <= x <= MAX_X and 0 <= y <= MAX_Y:
                        cur[fid] = (x, y, max(1, min(255, w)))

            # Release lifted fingers
            for fid in list(active_slots.keys()):
                if fid not in cur:
                    emit(ufd, EV_ABS, ABS_MT_SLOT, fid)
                    emit(ufd, EV_ABS, ABS_MT_TRACKING_ID, -1)
                    del active_slots[fid]

            # Update/press active fingers
            for fid, (x, y, w) in cur.items():
                emit(ufd, EV_ABS, ABS_MT_SLOT, fid)
                if fid not in active_slots:
                    active_slots[fid] = next_tid
                    next_tid = (next_tid % 60000) + 1
                    emit(ufd, EV_ABS, ABS_MT_TRACKING_ID, active_slots[fid])
                emit(ufd, EV_ABS, ABS_MT_POSITION_X, x)
                emit(ufd, EV_ABS, ABS_MT_POSITION_Y, y)
                emit(ufd, EV_ABS, ABS_MT_TOUCH_MAJOR, w)

            # Single-touch compatibility mirror (first active finger)
            if cur:
                first_fid = min(cur.keys())
                fx, fy, _ = cur[first_fid]
                emit(ufd, EV_ABS, ABS_X, fx)
                emit(ufd, EV_ABS, ABS_Y, fy)
                emit(ufd, EV_KEY, BTN_TOUCH, 1)
            else:
                emit(ufd, EV_KEY, BTN_TOUCH, 0)

            emit(ufd, EV_SYN, SYN_REPORT, 0)

            if debug and (cur or active_slots):
                pts = " ".join(f"id{k}:({v[0]},{v[1]})" for k, v in sorted(cur.items()))
                print(f"MT cnt={len(cur)} {pts}", flush=True)

            try:
                i2c_write(ifd, REG_EVENT, b"\x00")
            except OSError:
                pass
            time.sleep(0.006)
    finally:
        fcntl.ioctl(ufd, UI_DEV_DESTROY)
        os.close(ufd)
        os.close(ifd)


if __name__ == "__main__":
    main()
