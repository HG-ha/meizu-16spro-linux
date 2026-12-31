#!/bin/sh
# Unified bare-metal userspace service starter for Meizu 16s Pro (m1973)
# Starts DBus, firmware extraction, rmtfs/tqftpserv, NetworkManager, BlueZ, SSH, touch, GUI, and hw_buttons.
set -u
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export LANG=zh_CN.UTF-8
export LC_ALL=zh_CN.UTF-8
export LANGUAGE=zh_CN:zh
export MUSL_LOCPATH=/usr/share/i18n/locales/musl
export DISPLAY=:0
export HOME=/root
export XDG_RUNTIME_DIR=/tmp/runtime-root
mkdir -p "$XDG_RUNTIME_DIR" /run/dbus /var/run/dbus /var/lib/NetworkManager /var/log
chmod 700 "$XDG_RUNTIME_DIR"

echo "[svc] starting udevd..."
pgrep -x udevd >/dev/null 2>&1 || /sbin/udevd --daemon
sleep 0.5

echo "[svc] starting system dbus..."
[ -S /run/dbus/system_bus_socket ] || dbus-daemon --system --fork 2>/dev/null || true
sleep 0.4

echo "[svc] generating hostkeys & starting sshd..."
[ -f /etc/ssh/ssh_host_ed25519_key ] || ssh-keygen -A >/dev/null 2>&1 || true
pgrep -x sshd >/dev/null 2>&1 || /usr/sbin/sshd 2>/dev/null || true

echo "[svc] extracting stock firmware (ro) & checking remoteproc/wifi..."
[ -x /usr/local/bin/extract_firmware.sh ] && /usr/local/bin/extract_firmware.sh / >/tmp/fw.log 2>&1 || true

# Qualcomm MPSS/WCN3990 helper daemons (only if installed)
if command -v rmtfs >/dev/null 2>&1; then
    pgrep -x rmtfs >/dev/null 2>&1 || rmtfs -r -P -s >/tmp/rmtfs.log 2>&1 &
fi
if command -v tqftpserv >/dev/null 2>&1; then
    pgrep -x tqftpserv >/dev/null 2>&1 || tqftpserv >/tmp/tqftpserv.log 2>&1 &
fi

# NetworkManager + wpa_supplicant (usb0 stays unmanaged in 10-m1973.conf!)
if command -v NetworkManager >/dev/null 2>&1; then
    pgrep -x NetworkManager >/dev/null 2>&1 || NetworkManager >/tmp/nm.log 2>&1 &
fi

# BlueZ Bluetooth daemon
if command -v bluetoothd >/dev/null 2>&1; then
    pgrep -x bluetoothd >/dev/null 2>&1 || bluetoothd >/tmp/bt.log 2>&1 &
fi

# Single-instance Goodix GT9886 10-finger MT touch daemon
if ! pgrep -f '/usr/local/bin/gt9886_touch.py' >/dev/null 2>&1; then
    python3 /usr/local/bin/gt9886_touch.py >/tmp/gt9886.log 2>&1 &
    sleep 0.6
fi

# Start XFCE4 desktop
if ! pgrep -x Xorg >/dev/null 2>&1; then
    /usr/local/bin/start-gui >/tmp/gui.log 2>&1 &
    sleep 6
fi

# Apply OLED theme, rounded-corner safe areas, Meizu slogan wallpaper & applets
/usr/local/bin/rice_desktop.sh >/tmp/rice.log 2>&1 || true

# Start hardware button daemon (Power menu / OLED blackout / Volume HUD / OSK chord)
pkill -f '/usr/local/bin/hw_buttons.py' 2>/dev/null || true
python3 /usr/local/bin/hw_buttons.py >/tmp/hw_buttons.log 2>&1 &

echo "[svc] ALL_SERVICES_STARTED"
