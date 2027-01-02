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
mkdir -p "$XDG_RUNTIME_DIR" /run/dbus /var/run/dbus /var/lib/NetworkManager /var/log /sys/fs/cgroup /run/media
chmod 700 "$XDG_RUNTIME_DIR"
# Mount cgroup v2 inside chroot so dockerd works out of the box when started
grep -q ' /sys/fs/cgroup ' /proc/mounts 2>/dev/null || mount -t cgroup2 none /sys/fs/cgroup 2>/dev/null || true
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

# Restore persisted state from /dev/sda14 (STRICTLY read-only mount; zero writes during load)
PERSIST_SSH_MISSING=0
load_persist() {
    if [ -e /dev/disk/by-label/m1973-linux ]; then
        local rdev ldev rreal
        rdev=$(awk '$2 == "/" {print $1; exit}' /proc/mounts 2>/dev/null || true)
        ldev=$(readlink -f /dev/disk/by-label/m1973-linux 2>/dev/null || true)
        rreal=$(readlink -f "$rdev" 2>/dev/null || true)
        [ -n "$ldev" ] && [ -n "$rreal" ] && [ "$rreal" = "$ldev" ] && return 0
    fi
    [ -b /dev/sda14 ] || return 0
    local mnt=/tmp/.m1973_pmnt
    local pdir="$mnt/meizu-linux/persist"
    mkdir -p "$mnt"
    if ! mount -o ro /dev/sda14 "$mnt" 2>/dev/null; then
        rmdir "$mnt" 2>/dev/null || true
        return 0
    fi
    if [ -f "$mnt/meizu-linux/rootfs.sqfs" ]; then
        if [ ! -s "$pdir/ssh/ssh_host_ed25519_key" ]; then
            PERSIST_SSH_MISSING=1
        fi
        if [ -d "$pdir" ]; then
            echo "[svc] loading persisted state (ro) from /dev/sda14..."
            if [ -d "$pdir/ssh" ]; then
                mkdir -p /etc/ssh
                for f in "$pdir/ssh"/ssh_host_*; do
                    [ -f "$f" ] || continue
                    bn=$(basename "$f")
                    cp -f "$f" "/etc/ssh/$bn" 2>/dev/null || true
                    case "$bn" in
                        *.pub) chmod 644 "/etc/ssh/$bn" 2>/dev/null || true ;;
                        *)     chmod 600 "/etc/ssh/$bn" 2>/dev/null || true ;;
                    esac
                done
            fi
            if [ -d "$pdir/nm-connections" ]; then
                mkdir -p /etc/NetworkManager/system-connections
                for f in "$pdir/nm-connections"/*; do
                    [ -f "$f" ] || continue
                    bn=$(basename "$f")
                    cp -f "$f" "/etc/NetworkManager/system-connections/$bn" 2>/dev/null || true
                    chmod 600 "/etc/NetworkManager/system-connections/$bn" 2>/dev/null || true
                done
            fi
            if [ -d "$pdir/bluetooth" ]; then
                mkdir -p /var/lib/bluetooth
                chmod 700 /var/lib/bluetooth 2>/dev/null || true
                cp -a "$pdir/bluetooth/." /var/lib/bluetooth/ 2>/dev/null || true
            fi
            if [ -s "$pdir/m1973_rotation" ]; then
                mkdir -p /root/.config
                cp -f "$pdir/m1973_rotation" /root/.config/m1973_rotation 2>/dev/null || true
            fi
            if [ -s "$pdir/m1973_volume" ]; then
                cp -f "$pdir/m1973_volume" /tmp/m1973_volume 2>/dev/null || true
            fi
            if [ -s "$pdir/machine-id" ]; then
                cp -f "$pdir/machine-id" /etc/machine-id 2>/dev/null || true
                chmod 444 /etc/machine-id 2>/dev/null || true
            fi
        fi
    fi
    umount "$mnt" 2>/dev/null || true
    if [ -d "$mnt" ] && ! awk -v m="$mnt" '$2 == m {found=1} END {exit !found}' /proc/mounts 2>/dev/null; then
        rmdir "$mnt" 2>/dev/null || true
    fi
}
load_persist

# Ensure kernel request_firmware() resolves into our Alpine rootfs (host initramfs has no /lib/firmware)
if [ -w /sys/module/firmware_class/parameters/path ] && grep -q ' /mnt/alpine ' /proc/mounts 2>/dev/null; then
    printf '%s' /mnt/alpine/lib/firmware > /sys/module/firmware_class/parameters/path 2>/dev/null || true
fi

echo "[svc] starting system dbus..."
[ -S /run/dbus/system_bus_socket ] || dbus-daemon --system --fork 2>/dev/null || true
sleep 0.4

echo "[svc] generating hostkeys & starting sshd..."
SSH_KEY_GENERATED=0
if [ ! -f /etc/ssh/ssh_host_ed25519_key ]; then
    ssh-keygen -A >/dev/null 2>&1 && SSH_KEY_GENERATED=1 || true
fi
if [ "$SSH_KEY_GENERATED" = "1" ] || [ "$PERSIST_SSH_MISSING" = "1" ]; then
    [ -x /usr/local/bin/m1973-persist-save ] && /usr/local/bin/m1973-persist-save ssh >/dev/null 2>&1 || true
fi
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

# Safely load peripheral/filesystem helper modules if built (do NOT auto-start adsp/cdsp/slpi yet)
for m in typec_qcom_pmic qcom_usb_vbus exfat ntfs3 uas fuse btrfs snd_usb_audio hid_multitouch; do
    modprobe "$m" 2>/dev/null || true
done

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
rm -f /run/m1973_mpss_done
(
    exec >/tmp/wifi_init.log 2>&1
    trap 'touch /run/m1973_mpss_done 2>/dev/null || true' EXIT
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
        touch /run/m1973_mpss_done 2>/dev/null || true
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
        else
            echo "[wifi-init] wlan0 did not appear"
        fi
    fi
    touch /run/m1973_mpss_done 2>/dev/null || true
) &

# Periodic NTP sync loop over ANY interface with a default route (never hardcoded to wlan0, no timeout cap)
if command -v ntpd >/dev/null 2>&1; then
    (
        NTP_LOG=/tmp/ntp.log
        while true; do
            if ip route show default 2>/dev/null | grep -q '^default '; then
                ts_start=$(date -u '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null || date)
                ntp_out=$(ntpd -q -n -p ntp.aliyun.com -p pool.ntp.org 2>&1)
                ntp_rc=$?
                ts_end=$(date -u '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null || date)
                printf '[%s -> %s] rc=%d %s\n' "$ts_start" "$ts_end" "$ntp_rc" "$(printf '%s' "$ntp_out" | tr '\n' ' ')" >>"$NTP_LOG"
                if [ "$ntp_rc" -eq 0 ]; then
                    sleep 1800
                else
                    sleep 20
                fi
            else
                sleep 10
            fi
        done
    ) &
fi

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
        # Wait for early-boot hci_qca 0xfc00 retries to finish (~9.2s) and for MPSS PMU rails to settle
        up_s=$(cut -d. -f1 /proc/uptime 2>/dev/null || echo 15)
        [ "$up_s" -lt 12 ] && sleep $(( 12 - up_s ))
        for _ in $(seq 1 30); do
            [ -e /run/m1973_mpss_done ] && break
            sleep 0.5
        done
        rfkill unblock bluetooth 2>/dev/null || true
        # Ensure org.bluez is actually answering on system DBus before rebinding serial0-0
        for _ in $(seq 1 20); do
            if pgrep -x bluetoothd >/dev/null 2>&1; then
                if command -v dbus-send >/dev/null 2>&1; then
                    dbus-send --system --dest=org.bluez --print-reply / org.freedesktop.DBus.Peer.Ping >/dev/null 2>&1 && break
                elif command -v bluetoothctl >/dev/null 2>&1; then
                    bluetoothctl show >/dev/null 2>&1 && break
                else
                    break
                fi
            fi
            sleep 0.4
        done

        bt_has_ctrl() {
            command -v bluetoothctl >/dev/null 2>&1 || return 1
            bluetoothctl list 2>/dev/null | grep -q '^Controller '
        }
        bt_is_unconf() {
            command -v bluetoothctl >/dev/null 2>&1 || return 1
            bluetoothctl -- mgmt.extinfo 2>/dev/null | grep -qi 'Unconfigured controller' && return 0
            bluetoothctl -- mgmt.info 2>/dev/null | grep -qi 'Unconfigured controller' && return 0
            return 1
        }

        if command -v bluetoothctl >/dev/null 2>&1; then
            round=0
            for backoff in 2 4 6 8 10; do
                if bt_has_ctrl || bt_is_unconf; then
                    echo "[bt-init] controller detected before rebind round $(( round + 1 ))"
                    break
                fi
                round=$(( round + 1 ))
                echo "[bt-init] rebinding serial0-0 round $round/5 (uptime=$(cut -d' ' -f1 /proc/uptime)s)..."
                printf '%s' serial0-0 > /sys/bus/serial/drivers/hci_uart_qca/unbind 2>/dev/null || true
                sleep 0.5
                printf '%s' serial0-0 > /sys/bus/serial/drivers/hci_uart_qca/bind 2>/dev/null || true
                sleep 3.0
                if bt_has_ctrl || bt_is_unconf; then
                    break
                fi
                if [ "$round" -lt 5 ]; then
                    echo "[bt-init] round $round failed; backing off ${backoff}s..."
                    sleep "$backoff"
                fi
            done
            if bt_is_unconf; then
                SER=$(tr ' ' '\n' < /proc/cmdline 2>/dev/null | grep '^androidboot.serialno=' | head -n1 | cut -d= -f2)
                [ -z "$SER" ] && SER="$(cat /etc/machine-id 2>/dev/null || echo meizu-m1973)"
                MAC=$(python3 -c 'import hashlib,sys; h=hashlib.sha256(sys.argv[1].encode()).digest(); print(":".join(f"{b:02X}" for b in [(h[0]&0xFC)|0x02,h[1],h[2],h[3],h[4],h[5]]))' "$SER")
                echo "[bt-init] configuring public-addr $MAC"
                printf 'menu mgmt\nselect 0\npublic-addr %s\nquit\n' "$MAC" | bluetoothctl >/dev/null 2>&1 || true
                for _ in $(seq 1 15); do
                    bt_has_ctrl && break
                    sleep 0.4
                done
            fi
            for _ in $(seq 1 15); do
                bt_has_ctrl && break
                sleep 0.4
            done
            if bluetoothctl power on >/tmp/bt_power.log 2>&1; then
                echo "[bt-init] power on OK"
            else
                echo "[bt-init] power on failed (rc=$?), retrying once: $(cat /tmp/bt_power.log 2>/dev/null | tr '\n' ' ')"
                sleep 1.5
                if bluetoothctl power on >/tmp/bt_power.log 2>&1; then
                    echo "[bt-init] power on OK (retry)"
                else
                    echo "[bt-init] power on retry failed (rc=$?): $(cat /tmp/bt_power.log 2>/dev/null | tr '\n' ' ')"
                fi
            fi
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

# Launch PipeWire + WirePlumber + pipewire-pulse inside the XFCE4 session bus
if command -v pipewire >/dev/null 2>&1; then
    (
        export HOME=/root
        export XDG_RUNTIME_DIR=/tmp/runtime-root
        mkdir -p "$XDG_RUNTIME_DIR"
        chmod 700 "$XDG_RUNTIME_DIR"
        XPID=$(pidof xfce4-session 2>/dev/null | awk '{print $1}')
        if [ -n "$XPID" ] && [ -r "/proc/$XPID/environ" ]; then
            DBUS_ADDR=$(tr '\0' '\n' < "/proc/$XPID/environ" | grep '^DBUS_SESSION_BUS_ADDRESS=' | head -n1 | cut -d= -f2-)
            [ -n "$DBUS_ADDR" ] && export DBUS_SESSION_BUS_ADDRESS="$DBUS_ADDR"
        fi
        pgrep -x pipewire >/dev/null 2>&1 || pipewire >/tmp/pipewire.log 2>&1 &
        for _ in $(seq 1 30); do
            [ -S "$XDG_RUNTIME_DIR/pipewire-0" ] && break
            sleep 0.2
        done
        if [ -S "$XDG_RUNTIME_DIR/pipewire-0" ]; then
            if command -v wireplumber >/dev/null 2>&1; then
                pgrep -x wireplumber >/dev/null 2>&1 || wireplumber >/tmp/wireplumber.log 2>&1 &
            fi
            if command -v pipewire-pulse >/dev/null 2>&1; then
                pgrep -x pipewire-pulse >/dev/null 2>&1 || pipewire-pulse >/tmp/pipewire-pulse.log 2>&1 &
            fi
        else
            echo "[pipewire] socket $XDG_RUNTIME_DIR/pipewire-0 did not appear" >>/tmp/pipewire.log
        fi
    ) &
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
