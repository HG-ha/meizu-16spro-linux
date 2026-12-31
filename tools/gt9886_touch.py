#!/usr/bin/env python3
"""
Lightweight Goodix GT9886 (Normandy) I2C -> /dev/uinput touchscreen daemon
for Meizu 16s Pro (m1973) running Mainline Linux 7.4.

Hardware verified from live m1973 dtbo_4.dts + i2cdetect:
  Bus   : /dev/i2c-0 (qupv3_se17_i2c @ 0xc80000)
  Addr  : 0x5d
  Reset : GPIO 54 (held high by ts_reset_hog in DTS)
  IRQ   : GPIO 117
  Panel : 1080 x 2232
"""
import fcntl
import os
import struct
import sys
import time

I2C_SLAVE = 0x0703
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
ABS_MT_POSITION_X = 0x35
ABS_MT_POSITION_Y = 0x36
ABS_MT_TRACKING_ID = 0x39

MAX_X = 1080
MAX_Y = 2232
TOUCH_ADDR = 0x5d
REG_EVENT = 0x4100


def i2c_read(fd, reg, length):
    wbuf = bytes([(reg >> 8) & 0xff, reg & 0xff])
    rbuf = bytearray(length)
    # Keep simple write+read via i2c-dev file ops for portability
    os.write(fd, wbuf)
    return os.read(fd, length)


def i2c_write(fd, reg, data):
    os.write(fd, bytes([(reg >> 8) & 0xff, reg & 0xff]) + data)


def create_uinput():
    ufd = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
    fcntl.ioctl(ufd, UI_SET_EVBIT, EV_SYN)
    fcntl.ioctl(ufd, UI_SET_EVBIT, EV_KEY)
    fcntl.ioctl(ufd, UI_SET_EVBIT, EV_ABS)
    fcntl.ioctl(ufd, UI_SET_KEYBIT, BTN_TOUCH)
    fcntl.ioctl(ufd, UI_SET_ABSBIT, ABS_X)
    fcntl.ioctl(ufd, UI_SET_ABSBIT, ABS_Y)
    fcntl.ioctl(ufd, UI_SET_PROPBIT, INPUT_PROP_DIRECT)

    # struct uinput_user_dev (name[80], id(4H), ff_effects_max(I), absmax[64], absmin[64], absfuzz[64], absflat[64])
    absmax = [0] * 64
    absmin = [0] * 64
    absfuzz = [0] * 64
    absflat = [0] * 64
    absmax[ABS_X] = MAX_X
    absmax[ABS_Y] = MAX_Y
    name = b"meizu-m1973-gt9886".ljust(80, b"\x00")
    uidev = name + struct.pack("<HHHHI", 0x18, 0x0416, 0x9886, 1, 0)
    uidev += struct.pack("<64i", *absmax)
    uidev += struct.pack("<64i", *absmin)
    uidev += struct.pack("<64i", *absfuzz)
    uidev += struct.pack("<64i", *absflat)
    os.write(ufd, uidev)
    fcntl.ioctl(ufd, UI_DEV_CREATE)
    return ufd


def emit(ufd, ev_type, code, value):
    # 24-byte struct input_event on arm64 (timeval tv_sec, tv_usec = 0 lets kernel timestamp)
    os.write(ufd, struct.pack("<qqHHi", 0, 0, ev_type, code, int(value)))


def main():
    probe_only = "--probe" in sys.argv
    ifd = os.open("/dev/i2c-0", os.O_RDWR)
    fcntl.ioctl(ifd, I2C_SLAVE, TOUCH_ADDR)

    if probe_only:
        print("Touch the screen now (watching 0x4100 for 10 seconds)...")
        t_end = time.time() + 10
        last = None
        while time.time() < t_end:
            data = i2c_read(ifd, REG_EVENT, 16)
            if data != last:
                print(time.strftime("%H:%M:%S"), data.hex(" "))
                last = data
            time.sleep(0.05)
        os.close(ifd)
        return

    ufd = create_uinput()
    touching = False
    try:
        while True:
            hdr = i2c_read(ifd, REG_EVENT, 2)
            status = hdr[0]
            if status & 0x80:
                cnt = status & 0x0f
                if cnt > 0:
                    pkt = i2c_read(ifd, REG_EVENT + 2, 8)
                    x = pkt[2] | (pkt[3] << 8)
                    y = pkt[4] | (pkt[5] << 8)
                    x = max(0, min(MAX_X, x))
                    y = max(0, min(MAX_Y, y))
                    emit(ufd, EV_ABS, ABS_X, x)
                    emit(ufd, EV_ABS, ABS_Y, y)
                    if not touching:
                        emit(ufd, EV_KEY, BTN_TOUCH, 1)
                        touching = True
                    emit(ufd, EV_SYN, SYN_REPORT, 0)
                elif touching:
                    emit(ufd, EV_KEY, BTN_TOUCH, 0)
                    emit(ufd, EV_SYN, SYN_REPORT, 0)
                    touching = False
                i2c_write(ifd, REG_EVENT, b"\x00")
            time.sleep(0.01)
    finally:
        fcntl.ioctl(ufd, UI_DEV_DESTROY)
        os.close(ufd)
        os.close(ifd)


if __name__ == "__main__":
    main()
