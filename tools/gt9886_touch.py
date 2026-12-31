#!/usr/bin/env python3
"""
Goodix GT9886 (Normandy) I2C_RDWR -> /dev/uinput touchscreen daemon
for Meizu 16s Pro (m1973) running Mainline Linux 7.4.

Hardware verified from live m1973 dtbo_4.dts + goodix_cfg_group.bin:
  Bus   : /dev/i2c-0 (qupv3_se17_i2c @ 0xc80000, 100 kHz PIO mode)
  Addr  : 0x5d
  Reset : GPIO 54 (held high by ts_reset_hog in DTS)
  IRQ   : GPIO 117
  PID   : 0x4535 ("9886"), VID: 0x453d (07 02 02 18)
  Event : 0x4100 -> [0]=event_status (0x80=ready), [1]=touch_num (low 4 bits),
                    then 8 bytes/point at +2: [0]=id, [1..2]=x LE16, [3..4]=y LE16, [5]=w
  Clear : write 0x00 to 0x4100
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

MAX_X = 1080
MAX_Y = 2232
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


def create_uinput():
    ufd = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
    fcntl.ioctl(ufd, UI_SET_EVBIT, EV_SYN)
    fcntl.ioctl(ufd, UI_SET_EVBIT, EV_KEY)
    fcntl.ioctl(ufd, UI_SET_EVBIT, EV_ABS)
    fcntl.ioctl(ufd, UI_SET_KEYBIT, BTN_TOUCH)
    fcntl.ioctl(ufd, UI_SET_ABSBIT, ABS_X)
    fcntl.ioctl(ufd, UI_SET_ABSBIT, ABS_Y)
    fcntl.ioctl(ufd, UI_SET_PROPBIT, INPUT_PROP_DIRECT)

    absmax = [0] * 64
    absmax[ABS_X] = MAX_X
    absmax[ABS_Y] = MAX_Y
    name = b"meizu-m1973-gt9886".ljust(80, b"\x00")
    uidev = name + struct.pack("<HHHHI", 0x18, 0x0416, 0x9886, 1, 0)
    uidev += struct.pack("<64i", *absmax)
    uidev += struct.pack("<192i", *([0] * 192))
    os.write(ufd, uidev)
    fcntl.ioctl(ufd, UI_DEV_CREATE)
    return ufd


def emit(ufd, ev_type, code, value):
    os.write(ufd, struct.pack("<qqHHi", 0, 0, ev_type, code, int(value)))


def disable_doze(fd):
    """Disable Goodix Normandy I2C doze mode (mandatory for clean I2C reads)."""
    for _ in range(10):
        i2c_write(fd, REG_DOZE_CTRL, bytes([DOZE_DISABLE]))
        for _ in range(10):
            time.sleep(0.01)
            stat = i2c_read(fd, REG_DOZE_STAT, 1)[0]
            if stat == DOZE_CLOSED:
                return True
    return False


def main():
    debug = "--debug" in sys.argv
    ifd = os.open("/dev/i2c-0", os.O_RDWR)

    ok = disable_doze(ifd)
    pid = i2c_read(ifd, REG_PID, 4)
    vid = i2c_read(ifd, REG_VID, 4)
    print(f"GT9886 doze_off={ok} PID={pid!r} VID={vid.hex(' ')}", flush=True)

    if "--probe" in sys.argv:
        print("Watching 0x4100 for 10s...", flush=True)
        t_end = time.time() + 10
        last = None
        while time.time() < t_end:
            data = i2c_read(ifd, REG_EVENT, 12)
            if data != last:
                print(time.strftime("%H:%M:%S"), data.hex(" "), flush=True)
                last = data
            if data[0] & 0x80:
                i2c_write(ifd, REG_EVENT, b"\x00")
            time.sleep(0.02)
        os.close(ifd)
        return

    # Clear any stale startup event
    try:
        i2c_write(ifd, REG_EVENT, b"\x00")
    except OSError:
        pass

    ufd = create_uinput()
    touching = False
    try:
        while True:
            try:
                buf = i2c_read(ifd, REG_EVENT, 12)
            except OSError:
                time.sleep(0.01)
                continue

            status = buf[0]
            if status & 0x80:
                cnt = buf[1] & 0x0f
                if 0 < cnt <= 10:
                    # Normandy point 0 starts at buf[2]: id, x_lo, x_hi, y_lo, y_hi, w
                    x = buf[3] | (buf[4] << 8)
                    y = buf[5] | (buf[6] << 8)
                    if 0 <= x <= MAX_X and 0 <= y <= MAX_Y:
                        if debug:
                            print(f"TOUCH cnt={cnt} x={x} y={y} raw={buf.hex(' ')}", flush=True)
                        emit(ufd, EV_ABS, ABS_X, x)
                        emit(ufd, EV_ABS, ABS_Y, y)
                        if not touching:
                            emit(ufd, EV_KEY, BTN_TOUCH, 1)
                            touching = True
                        emit(ufd, EV_SYN, SYN_REPORT, 0)
                elif cnt == 0 and touching:
                    if debug:
                        print("RELEASE", flush=True)
                    emit(ufd, EV_KEY, BTN_TOUCH, 0)
                    emit(ufd, EV_SYN, SYN_REPORT, 0)
                    touching = False
                try:
                    i2c_write(ifd, REG_EVENT, b"\x00")
                except OSError:
                    pass
            time.sleep(0.008)
    finally:
        fcntl.ioctl(ufd, UI_DEV_DESTROY)
        os.close(ufd)
        os.close(ifd)


if __name__ == "__main__":
    main()
