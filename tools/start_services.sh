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
export GSK_RENDERER=cairo
export LIBGL_ALWAYS_SOFTWARE=1
export NO_AT_BRIDGE=0
mkdir -p "$XDG_RUNTIME_DIR" /run/dbus /var/run/dbus /var/lib/NetworkManager /var/log
chmod 700 "$XDG_RUNTIME_DIR"
cd /root 2>/dev/null || true

# Advance the real boot splash progress bar on /dev/fb0 while desktop is still starting
splash_progress() {
    [ -e /run/m1973_splash_active ] || return 0
    [ -S /tmp/.X11-unix/X0 ] && return 0
    [ -s /run/m1973_pbar_fill ] && [ -s /run/m1973_pbar_tip ] || return 0
    [ -c /dev/fb0 ] || return 0
    local pct="${1:-0}"
    [ "$pct" -lt 0 ] && pct=0
    [ "$pct" -gt 100 ] && pct=100
    local fill=$(( pct * 400 / 100 ))
    [ "$fill" -le 0 ] && return 0
    local body="$fill"
    local tip_px=0
    if [ "$fill" -gt 4 ]; then
        body=$(( fill - 4 ))
        tip_px=4
    fi
    for row in 1560 1561 1562; do
        local base=$(( row * 1080 + 340 ))
        [ "$body" -gt 0 ] && dd if=/run/m1973_pbar_fill of=/dev/fb0 bs=4 count="$body" seek="$base" conv=notrunc 2>/dev/null || true
        [ "$tip_px" -gt 0 ] && dd if=/run/m1973_pbar_tip of=/dev/fb0 bs=4 count="$tip_px" seek=$(( base + body )) conv=notrunc 2>/dev/null || true
    done
}

echo "[svc] starting udevd..."
pgrep -x udevd >/dev/null 2>&1 || /sbin/udevd --daemon
sleep 0.5
udevadm trigger --subsystem-match=block >/dev/null 2>&1 || true
udevadm settle --timeout=5 >/dev/null 2>&1 || true
splash_progress 64

# Ensure kernel request_firmware() resolves into our Alpine rootfs (host initramfs has no /lib/firmware)
if [ -w /sys/module/firmware_class/parameters/path ] && grep -q ' /mnt/alpine ' /proc/mounts 2>/dev/null; then
    printf '%s' /mnt/alpine/lib/firmware > /sys/module/firmware_class/parameters/path 2>/dev/null || true
fi

echo "[svc] starting system dbus..."
[ -S /run/dbus/system_bus_socket ] || dbus-daemon --system --fork 2>/dev/null || true
sleep 0.4

echo "[svc] generating hostkeys & starting sshd..."
[ -f /etc/ssh/ssh_host_ed25519_key ] || ssh-keygen -A >/dev/null 2>&1 || true
pgrep -x sshd >/dev/null 2>&1 || /usr/sbin/sshd 2>/dev/null || true

echo "[svc] extracting stock firmware (ro)..."
[ -x /usr/local/bin/extract_firmware.sh ] && /usr/local/bin/extract_firmware.sh / --no-start-rproc >/tmp/fw.log 2>&1 || true
splash_progress 72

# Load native msm_drm + sofef00m-m1973 panel BEFORE starting Xorg (instant xrandr rotation + hw backlight/blank!)
configure_display_driver() {
    mkdir -p /etc/X11/xorg.conf.d
    DRM_CARD=""
    if [ "${ENABLE_MSM_DRM:-1}" != "0" ] && [ -f "/lib/modules/$(uname -r)/kernel/drivers/gpu/drm/msm/msm.ko" ]; then
        rm -f /run/m1973_splash_active /run/m1973_pbar_fill /run/m1973_pbar_tip
        for m in panel-samsung-sofef00 dispcc-sm8250 qcom-refgen-regulator msm; do
            modprobe "$m" >/tmp/msm_load.log 2>&1 || echo "[svc] modprobe $m failed" >>/tmp/msm_load.log
        done
        for _ in $(seq 1 25); do
            for conn in /sys/class/drm/card*-DSI-1; do
                if [ -e "$conn" ]; then
                    cbase=$(basename "$conn")
                    DRM_CARD="${cbase%%-DSI-1}"
                    break
                fi
            done
            [ -n "$DRM_CARD" ] && break
            sleep 0.2
        done
    fi
    if [ -n "$DRM_CARD" ] && [ -c "/dev/dri/$DRM_CARD" ]; then
        rm -f /etc/X11/xorg.conf.d/10-fbdev.conf
        cat > /etc/X11/xorg.conf.d/10-modesetting.conf <<XMOD
Section "Device"
    Identifier "MSM"
    Driver "modesetting"
    Option "kmsdev" "/dev/dri/${DRM_CARD}"
    Option "AccelMethod" "none"
    Option "ShadowFB" "true"
EndSection
Section "Screen"
    Identifier "Screen0"
    Device "MSM"
EndSection
XMOD
        echo "[svc] display: native modesetting on /dev/dri/${DRM_CARD} (DSI-1)"
    else
        rm -f /etc/X11/xorg.conf.d/10-modesetting.conf
        cat > /etc/X11/xorg.conf.d/10-fbdev.conf <<XFB
Section "Device"
    Identifier "FBDev"
    Driver "fbdev"
    Option "fbdev" "/dev/fb0"
    Option "ShadowFB" "true"
EndSection
Section "Screen"
    Identifier "Screen0"
    Device "FBDev"
EndSection
XFB
        echo "[svc] display: safe fbdev fallback (/dev/fb0)"
    fi
}
configure_display_driver

# Qualcomm MPSS/WCN3990 helper daemons MUST run before starting remoteproc_mpss (modem)
if [ "${ENABLE_MODEM:-0}" = "1" ]; then
    if command -v qrtr-ns >/dev/null 2>&1; then
        pgrep -x qrtr-ns >/dev/null 2>&1 || qrtr-ns -f >/tmp/qrtr.log 2>&1 &
    fi
    if command -v rmtfs >/dev/null 2>&1; then
        pgrep -x rmtfs >/dev/null 2>&1 || rmtfs -r -P -s >/tmp/rmtfs.log 2>&1 &
    fi
    if command -v tqftpserv >/dev/null 2>&1; then
        pgrep -x tqftpserv >/dev/null 2>&1 || tqftpserv >/tmp/tqftpserv.log 2>&1 &
    fi
    sleep 0.6
    for rp in /sys/class/remoteproc/remoteproc*; do
        [ -r "$rp/name" ] || continue
        nm=$(cat "$rp/name" 2>/dev/null || true)
        st=$(cat "$rp/state" 2>/dev/null || true)
        if [ "$st" = "offline" ] && echo "$nm" | grep -qiE "modem|mpss|4080000"; then
            if [ -f /lib/firmware/qcom/sm8150/modem.mdt ]; then
                echo -n "qcom/sm8150/modem.mdt" > "$rp/firmware" 2>/dev/null || true
            fi
            echo "[svc] starting remoteproc $(basename "$rp") ($nm)..."
            echo start > "$rp/state" 2>>/tmp/fw.log || echo "[svc] remoteproc start failed (see dmesg)"
        fi
    done
fi

# Wipe stale Docker build resolv.conf remnant so NetworkManager writes live DNS cleanly
if [ -f /etc/resolv.conf ] && grep -q 'Docker Engine' /etc/resolv.conf 2>/dev/null; then
    : > /etc/resolv.conf
fi

# NetworkManager + wpa_supplicant (usb0 stays unmanaged in 10-m1973.conf!)
if command -v wpa_supplicant >/dev/null 2>&1; then
    pgrep -x wpa_supplicant >/dev/null 2>&1 || wpa_supplicant -u -s -O /run/wpa_supplicant >/tmp/wpa.log 2>&1 &
fi
if command -v NetworkManager >/dev/null 2>&1; then
    pgrep -x NetworkManager >/dev/null 2>&1 || NetworkManager >/tmp/nm.log 2>&1 &
fi

# Background WCN3998 Wi-Fi (MPSS remoteproc + rmtfs + tqftpserv + ath10k_snoc with stock board.bin!)
# Requires board-2.bin* removed (done by extract_firmware.sh) so ath10k loads real stock bdwlan.bin.
(
    exec >/tmp/wifi_init.log 2>&1
    if [ "${ENABLE_WIFI:-1}" = "1" ] && [ -s /lib/firmware/ath10k/WCN3990/hw1.0/board.bin ] && [ -f /lib/firmware/qcom/sm8150/modem.mdt ]; then
        rm -f /lib/firmware/ath10k/WCN3990/hw1.0/board-2.bin /lib/firmware/ath10k/WCN3990/hw1.0/board-2.bin.zst
        modprobe qcom_q6v5_pas 2>/dev/null || true
        for _ in $(seq 1 15); do
            [ -e /sys/class/remoteproc/remoteproc0/state ] && break
            sleep 0.2
        done
        if command -v tqftpserv >/dev/null 2>&1; then
            pgrep -x tqftpserv >/dev/null 2>&1 || tqftpserv >/tmp/tqftpserv.log 2>&1 &
        fi
        if command -v rmtfs >/dev/null 2>&1; then
            pgrep -x rmtfs >/dev/null 2>&1 || rmtfs -r -P -s >/tmp/rmtfs.log 2>&1 &
        fi
        sleep 0.8
        for rp in /sys/class/remoteproc/remoteproc*; do
            [ -r "$rp/name" ] || continue
            nm=$(cat "$rp/name" 2>/dev/null || true)
            st=$(cat "$rp/state" 2>/dev/null || true)
            if [ "$st" = "offline" ] && echo "$nm" | grep -qiE "modem|mpss|4080000"; then
                printf '%s' "qcom/sm8150/modem.mdt" > "$rp/firmware" 2>/dev/null || true
                echo "[wifi-init] starting $(basename "$rp") ($nm)..."
                echo start > "$rp/state" 2>/dev/null || true
                for _ in $(seq 1 20); do
                    [ "$(cat "$rp/state" 2>/dev/null)" = "running" ] && break
                    sleep 0.2
                done
            fi
        done
        sleep 1.0
        modprobe ath10k_core 2>/dev/null || true
        modprobe ath10k_snoc 2>/dev/null || true
        for _ in $(seq 1 30); do
            [ -d /sys/class/net/wlan0 ] && break
            sleep 0.3
        done
        if [ -d /sys/class/net/wlan0 ]; then
            echo "[wifi-init] wlan0 ONLINE ($(cat /sys/class/net/wlan0/address 2>/dev/null))"
            for _ in $(seq 1 20); do
                nmcli general status >/dev/null 2>&1 && break
                sleep 0.3
            done
            nmcli radio wifi on >/dev/null 2>&1 || true
            # Top-right Wi-Fi icon is now rendered natively by hw_buttons.py (unified with wifi_settings.sh)
            pkill -x nm-applet 2>/dev/null || true
            # Auto-sync clock once Wi-Fi acquires a default route (Alpine may lack active nm-dispatcher)
            if command -v ntpd >/dev/null 2>&1; then
                (
                    for _ in $(seq 1 120); do
                        if ip route show default dev wlan0 2>/dev/null | grep -q '^default '; then
                            ntpd -q -n -p ntp.aliyun.com -p pool.ntp.org >/tmp/ntp.log 2>&1 && break
                        fi
                        sleep 5
                    done
                ) &
            fi
        else
            echo "[wifi-init] wlan0 did not appear"
        fi
    fi
) &

# BlueZ Bluetooth daemon (Alpine installs bluetoothd under /usr/lib/bluetooth/)
BT_BIN=""
for cand in /usr/lib/bluetooth/bluetoothd /usr/libexec/bluetooth/bluetoothd /usr/sbin/bluetoothd; do
    [ -x "$cand" ] && BT_BIN="$cand" && break
done
if [ -n "$BT_BIN" ]; then
    pgrep -x bluetoothd >/dev/null 2>&1 || "$BT_BIN" >/tmp/bt.log 2>&1 &
fi

# Background WCN3998 Bluetooth 5.0 post-boot wakeup + unique LAA public-address provisioning
(
    exec >/tmp/bt_init.log 2>&1
    if [ "${ENABLE_BT:-1}" = "1" ] && [ -d /sys/bus/serial/drivers/hci_uart_qca ] && [ -e /sys/bus/serial/devices/serial0-0 ]; then
        if [ -w /sys/module/firmware_class/parameters/path ] && grep -q ' /mnt/alpine ' /proc/mounts 2>/dev/null; then
            printf '%s' /mnt/alpine/lib/firmware > /sys/module/firmware_class/parameters/path 2>/dev/null || true
        fi
        # Wait for early-boot hci_qca 0xfc00 retries to finish (~9.2s) before rebinding serial0-0
        up_s=$(cut -d. -f1 /proc/uptime 2>/dev/null || echo 15)
        [ "$up_s" -lt 12 ] && sleep $(( 12 - up_s ))
        # Ensure bluetoothd is listening on D-Bus
        for _ in $(seq 1 10); do
            pgrep -x bluetoothd >/dev/null 2>&1 && break
            sleep 0.3
        done
        echo "[bt-init] rebinding serial0-0 (uptime=$(cut -d' ' -f1 /proc/uptime)s)..."
        printf '%s' serial0-0 > /sys/bus/serial/drivers/hci_uart_qca/unbind 2>/dev/null || true
        sleep 0.5
        printf '%s' serial0-0 > /sys/bus/serial/drivers/hci_uart_qca/bind 2>/dev/null || true
        sleep 3.0
        # Wait briefly if wifi_init PMU rails were still settling during first rebind (avoids -84 TLV mismatch)
        if command -v bluetoothctl >/dev/null 2>&1 && ! bluetoothctl list 2>/dev/null | grep -q '^Controller '; then
            if ! bluetoothctl -- mgmt.extinfo 2>/dev/null | grep -q 'Unconfigured controller'; then
                echo "[bt-init] retrying serial0-0 bind after PMU settle..."
                sleep 4.0
                printf '%s' serial0-0 > /sys/bus/serial/drivers/hci_uart_qca/unbind 2>/dev/null || true
                sleep 0.6
                printf '%s' serial0-0 > /sys/bus/serial/drivers/hci_uart_qca/bind 2>/dev/null || true
                sleep 3.2
            fi
        fi
        if command -v bluetoothctl >/dev/null 2>&1; then
            if bluetoothctl -- mgmt.extinfo 2>/dev/null | grep -q 'Unconfigured controller'; then
                SER=$(tr ' ' '\n' < /proc/cmdline 2>/dev/null | grep '^androidboot.serialno=' | head -n1 | cut -d= -f2)
                [ -z "$SER" ] && SER="$(cat /etc/machine-id 2>/dev/null || echo meizu-m1973)"
                MAC=$(python3 -c 'import hashlib,sys; h=hashlib.sha256(sys.argv[1].encode()).digest(); print(":".join(f"{b:02X}" for b in [(h[0]&0xFC)|0x02,h[1],h[2],h[3],h[4],h[5]]))' "$SER")
                echo "[bt-init] configuring public-addr $MAC"
                printf 'menu mgmt\nselect 0\npublic-addr %s\nquit\n' "$MAC" | bluetoothctl >/dev/null 2>&1 || true
                for _ in $(seq 1 15); do
                    bluetoothctl list 2>/dev/null | grep -q '^Controller ' && break
                    sleep 0.4
                done
            fi
            bluetoothctl power on >/dev/null 2>&1 || true
            echo "[bt-init] list: $(bluetoothctl list 2>/dev/null | tr '\n' ' ')"
            # Top-right Bluetooth icon is now rendered natively by hw_buttons.py (unified with bt_settings.sh)
            pkill -x blueman-applet 2>/dev/null || true
            pkill -x blueman-tray 2>/dev/null || true
        fi
    fi
) &

# Initialize persisted screen rotation before starting touch & GUI
if [ -s /root/.config/m1973_rotation ]; then
    cp -f /root/.config/m1973_rotation /run/m1973_rotation
else
    echo "normal" > /run/m1973_rotation
fi

# Single-instance Goodix GT9886 10-finger MT touch daemon
if ! pgrep -f '/usr/local/bin/gt9886_touch.py' >/dev/null 2>&1; then
    python3 /usr/local/bin/gt9886_touch.py >/tmp/gt9886.log 2>&1 &
    sleep 0.4
fi
splash_progress 88

# Preseed theme, SVG icons, GTK3 CSS & exact XFCE4 XML configs BEFORE Xorg/startxfce4 starts
# so top bar (96px) and bottom dock (128px) render cleanly on frame 1 (zero 26/48px flicker or pkill race!).
if [ -x /usr/local/bin/rice_desktop.sh ]; then
    /usr/local/bin/rice_desktop.sh --preseed >/tmp/rice_pre.log 2>&1 || true
fi

# Start XFCE4 desktop and wait honestly for X11 socket instead of blind sleep
if ! pgrep -x Xorg >/dev/null 2>&1; then
    splash_progress 96
    /usr/local/bin/start-gui >/tmp/gui.log 2>&1 &
    for _ in $(seq 1 30); do
        [ -S /tmp/.X11-unix/X0 ] && break
        sleep 0.2
    done
    # Stop touching /dev/fb0 immediately once Xorg owns the framebuffer
    rm -f /run/m1973_splash_active /run/m1973_pbar_fill /run/m1973_pbar_tip
    for _ in $(seq 1 25); do
        pidof xfce4-session >/dev/null 2>&1 && pidof xfdesktop >/dev/null 2>&1 && pidof xfce4-panel >/dev/null 2>&1 && break
        sleep 0.2
    done
    sleep 0.4
fi

# Launch terminal, conditional tray applets, and notifyd WITHOUT killing the preseeded panels
/usr/local/bin/rice_desktop.sh --post >/tmp/rice.log 2>&1 || true

# Re-apply persisted non-portrait rotation cleanly when native modesetting/xrandr is live
SAVED_ROT=$(cat /root/.config/m1973_rotation 2>/dev/null || echo normal)
if [ "$SAVED_ROT" != "normal" ] && [ -x /usr/local/bin/m1973-rotate ]; then
    /usr/local/bin/m1973-rotate "$SAVED_ROT" >/tmp/rot_init.log 2>&1 || true
fi

# Start hardware button daemon (Power menu / OLED blackout / Volume HUD / OSK chord)
pkill -f '/usr/local/bin/hw_buttons.py' 2>/dev/null || true
python3 /usr/local/bin/hw_buttons.py >/tmp/hw_buttons.log 2>&1 &

# Keep WeChat-style Pinyin keyboard resident (hidden) so AT-SPI2 focus auto-shows it instantly
if [ -x /usr/local/bin/m1973_kbd.py ]; then
    pgrep -f '/usr/local/bin/m1973_kbd.py' >/dev/null 2>&1 || \
        nohup python3 /usr/local/bin/m1973_kbd.py --hidden >/tmp/kbd.log 2>&1 &
fi

rm -f /run/m1973_splash_active /run/m1973_pbar_fill /run/m1973_pbar_tip
echo "[svc] ALL_SERVICES_STARTED"
