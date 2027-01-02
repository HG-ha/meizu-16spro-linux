#!/usr/bin/env bash
set -euo pipefail

# Builds a compact, zero-repartition SquashFS desktop image sized to fit inside
# Meizu 16s Pro /dev/sda14 (cache, ~458 MB free) without modifying Android userdata/system.
# Boots straight to XFCE4 + Chinese + GT9886 touch + Wi-Fi/BT + Onboard + Docker CLI
# via read-only SquashFS + tmpfs overlayfs.

export PATH="/Applications/Docker.app/Contents/Resources/bin:/opt/homebrew/bin:$PATH"
REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$REPO_DIR/rootfs"

OS_AUTHOR="${OS_AUTHOR:-HG-ha}"
OS_NAME="${OS_NAME:-Meizu 16s Pro Linux}"
OS_VERSION="${OS_VERSION:-7.4-m1973.1-lite}"
OS_REPO="${OS_REPO:-https://github.com/HG-ha/meizu-16spro-linux}"
OS_HOST="${OS_HOST:-meizu-16spro}"
SQFS_COMP="${SQFS_COMP:-xz}"

docker run --rm --platform linux/arm64 \
  -e OS_AUTHOR="$OS_AUTHOR" \
  -e OS_NAME="$OS_NAME" \
  -e OS_VERSION="$OS_VERSION" \
  -e OS_REPO="$OS_REPO" \
  -e OS_HOST="$OS_HOST" \
  -e SQFS_COMP="$SQFS_COMP" \
  -v "$REPO_DIR/rootfs:/out" \
  -v "$REPO_DIR/tools:/tools:ro" \
  -v "$REPO_DIR/docs/assets:/assets:ro" \
  -v "$REPO_DIR/out/modules:/kmods:ro" \
  alpine:latest sh -euxc '
    sed -i "s|dl-cdn.alpinelinux.org|mirrors.aliyun.com|g" /etc/apk/repositories
    apk update
    apk add --no-cache \
      openrc alpine-base eudev dbus squashfs-tools kmod \
      xorg-server xf86-video-fbdev xf86-input-libinput xinit xrandr xinput xdpyinfo xset \
      xfce4 xfce4-terminal \
      onboard xdotool py3-gobject3 \
      networkmanager networkmanager-cli networkmanager-wifi networkmanager-tui network-manager-applet networkmanager-lang \
      wpa_supplicant wireless-regdb iw qrtr rmtfs tqftpserv zstd \
      linux-firmware-ath10k linux-firmware-qca \
      bluez blueman blueman-lang \
      pipewire pipewire-spa-bluez pipewire-alsa wireplumber pipewire-pulse alsa-utils pavucontrol pavucontrol-lang xfce4-pulseaudio-plugin \
      exfatprogs ntfs-3g dosfstools e2fsprogs f2fs-tools fuse3 parted usbutils udisks2 gvfs flock util-linux-misc \
      mesa-dri-gallium mesa-vulkan-freedreno \
      xfce4-taskmanager xfce4-taskmanager-lang \
      xfce4-screenshooter xfce4-screenshooter-lang \
      xfce4-notifyd xfce4-notifyd-lang \
      mousepad mousepad-lang ristretto ristretto-lang \
      file-roller file-roller-lang 7zip \
      musl-locales musl-locales-lang tzdata \
      gtk+3.0-lang exo-lang libxfce4ui-lang libxfce4util-lang \
      xfce4-panel-lang xfce4-session-lang xfce4-terminal-lang \
      xfce4-settings-lang xfce4-appfinder-lang xfce4-power-manager-lang \
      xfdesktop-lang xfwm4-lang thunar-lang onboard-lang \
      font-dejavu font-noto-cjk \
      openssh bash sudo curl wget git python3 htop fastfetch nano \
      iproute2 iptables docker-cli docker-engine containerd runc

    # Grab only the tiny upstream Adreno SQE microcode (16 KiB) without bloating SqFS with 210 MiB of linux-firmware-qcom
    mkdir -p /lib/firmware/qcom
    if apk add --no-cache linux-firmware-qcom >/dev/null 2>&1; then
      cp -f /lib/firmware/qcom/a630_sqe.fw* /tmp/ 2>/dev/null || true
      apk del --purge linux-firmware-qcom >/dev/null 2>&1 || true
      mkdir -p /lib/firmware/qcom
      mv -f /tmp/a630_sqe.fw* /lib/firmware/qcom/ 2>/dev/null || true
    fi

    # Prune non-zh/en translations
    if [ -d /usr/share/locale ]; then
      for d in /usr/share/locale/*; do
        bn="$(basename "$d")"
        case "$bn" in
          zh*|en*) ;;
          *) rm -rf "$d" ;;
        esac
      done
    fi

    # Prune unneeded firmware blobs outside WCN3990 Wi-Fi & Cherokee BT (saves ~25 MB)
    if [ -d /lib/firmware/ath10k ]; then
      find /lib/firmware/ath10k -mindepth 1 -maxdepth 1 ! -name WCN3990 -exec rm -rf {} +
    fi
    if [ -d /lib/firmware/qca ]; then
      find /lib/firmware/qca -mindepth 1 -maxdepth 1 ! -name "crbtfw21*" ! -name "crnv21*" -exec rm -rf {} +
    fi

    # Keep only CJK SC Noto fonts (drop JP/KR/TC/HK variants to save ~60-90 MB!)
    if [ -d /usr/share/fonts ]; then
      find /usr/share/fonts -type f \( -iname "*CJKjp*" -o -iname "*CJKkr*" -o -iname "*CJKtc*" -o -iname "*CJKhk*" -o -iname "*Serif*" \) -delete || true
    fi

    # Locale & timezone
    mkdir -p /etc/profile.d
    cat >/etc/profile.d/locale.sh <<LOCSH
export LANG=zh_CN.UTF-8
export LC_ALL=zh_CN.UTF-8
export LANGUAGE=zh_CN:zh
export MUSL_LOCPATH=/usr/share/i18n/locales/musl
LOCSH
    chmod 644 /etc/profile.d/locale.sh
    ln -sf /usr/share/zoneinfo/Asia/Shanghai /etc/localtime
    echo "Asia/Shanghai" > /etc/timezone

    echo "$OS_HOST" > /etc/hostname
    echo "127.0.0.1 localhost $OS_HOST" > /etc/hosts
    echo "root:linux" | chpasswd
    sed -i "s/^#*PermitRootLogin.*/PermitRootLogin yes/" /etc/ssh/sshd_config
    sed -i "s/^#*PasswordAuthentication.*/PasswordAuthentication yes/" /etc/ssh/sshd_config

    cat >/etc/os-release <<OSREL
NAME="$OS_NAME"
ID=alpine
ID_LIKE=alpine
VERSION_ID=3.25.1
PRETTY_NAME="$OS_NAME ($OS_VERSION · Mainline 7.4 · Alpine 3.25)"
HOME_URL="$OS_REPO"
SUPPORT_URL="$OS_REPO/issues"
BUG_REPORT_URL="$OS_REPO/issues"
BUILD_ID="$OS_VERSION"
VARIANT="Bare-Metal ARM64 Lite (SquashFS)"
VARIANT_ID="m1973-mainline-lite"
AUTHOR="$OS_AUTHOR"
DEVICE="Meizu 16s Pro (m1973 / SM8150-AC)"
OSREL

    cat >/etc/lsb-release <<LSBREL
DISTRIB_ID="$OS_NAME"
DISTRIB_RELEASE="$OS_VERSION"
DISTRIB_CODENAME="m1973"
DISTRIB_DESCRIPTION="$OS_NAME by $OS_AUTHOR (Mainline Linux 7.4 · SquashFS Lite)"
LSBREL

    mkdir -p /etc/X11/xorg.conf.d
    cat >/etc/X11/xorg.conf.d/10-fbdev.conf <<"XCONF"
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
XCONF

    # Copy device scripts & offline Rime Pinyin dictionary
    cp /tools/gt9886_touch.py /tools/toggle_osk.sh /tools/hw_buttons.py /tools/gen_wallpaper.py /tools/extract_firmware.sh /tools/start_services.sh /tools/rice_desktop.sh /tools/wifi_settings.sh /tools/bt_settings.sh /tools/sound_settings.sh /tools/m1973-rotate /tools/m1973-display.py /tools/m1973-about.py /tools/m1973-screenshot.py /tools/m1973-persist-save /tools/m1973_kbd.py /usr/local/bin/
    mkdir -p /usr/local/share
    [ -f /tools/m1973_pinyin.json.gz ] && cp -f /tools/m1973_pinyin.json.gz /usr/local/share/m1973_pinyin.json.gz
    chmod +x /usr/local/bin/*.py /usr/local/bin/*.sh /usr/local/bin/m1973-rotate /usr/local/bin/m1973-persist-save
    sed -i "s/\r$//" /usr/local/bin/*.py /usr/local/bin/*.sh /usr/local/bin/m1973-rotate /usr/local/bin/m1973-persist-save

    # Bake compressed Style 6 JPEG wallpapers (~335 KB total vs 3.1 MB PNG!)
    mkdir -p /usr/share/backgrounds/meizu
    if [ -f /assets/wallpaper-portrait.jpg ]; then
      cp -f /assets/wallpaper-portrait.jpg /usr/share/backgrounds/meizu/wallpaper-portrait.jpg
    elif [ -f /assets/wallpaper.png ]; then
      cp -f /assets/wallpaper.png /usr/share/backgrounds/meizu/wallpaper-portrait.png
    fi
    if [ -f /assets/wallpaper-landscape.jpg ]; then
      cp -f /assets/wallpaper-landscape.jpg /usr/share/backgrounds/meizu/wallpaper-landscape.jpg
    elif [ -f /assets/wallpaper-landscape.png ]; then
      cp -f /assets/wallpaper-landscape.png /usr/share/backgrounds/meizu/wallpaper-landscape.png
    fi

    mkdir -p /etc/NetworkManager/conf.d
    cat >/etc/NetworkManager/conf.d/10-m1973.conf <<NMCFG
[main]
plugins=keyfile

[device]
wifi.backend=wpa_supplicant

[keyfile]
unmanaged-devices=interface-name:usb0
NMCFG

    mkdir -p /usr/share/applications
    cat >/usr/share/applications/m1973-wifi.desktop <<DESK
[Desktop Entry]
Version=1.0
Type=Application
Name=Wi-Fi 与网络设置
Exec=/usr/local/bin/wifi_settings.sh
Icon=network-wireless
Terminal=false
Categories=Settings;Network;
DESK

    cat >/usr/share/applications/m1973-bluetooth.desktop <<DESK
[Desktop Entry]
Version=1.0
Type=Application
Name=蓝牙设备
Exec=/usr/local/bin/bt_settings.sh
Icon=bluetooth
Terminal=false
Categories=Settings;HardwareSettings;
DESK

    cat >/usr/share/applications/m1973-sound.desktop <<DESK
[Desktop Entry]
Version=1.0
Type=Application
Name=声音与音量控制
Exec=/usr/local/bin/sound_settings.sh
Icon=audio-volume-high
Terminal=false
Categories=Settings;AudioVideo;
DESK

    cat >/usr/share/applications/m1973-display.desktop <<DESK
[Desktop Entry]
Version=1.0
Type=Application
Name=显示与屏幕旋转
Exec=/usr/local/bin/m1973-display.py
Icon=video-display
Terminal=false
Categories=Settings;HardwareSettings;
DESK

    cat >/usr/share/applications/m1973-about.desktop <<DESK
[Desktop Entry]
Version=1.0
Type=Application
Name=关于本机
Exec=/usr/local/bin/m1973-about.py
Icon=computer
Terminal=false
Categories=Settings;System;
DESK

    cat >/usr/share/applications/m1973-keyboard.desktop <<DESK
[Desktop Entry]
Version=1.0
Type=Application
Name=触控键盘
Exec=/usr/local/bin/toggle_osk.sh
Icon=input-keyboard
Terminal=false
Categories=Utility;
DESK

    cat >/usr/share/applications/m1973-power.desktop <<DESK
[Desktop Entry]
Version=1.0
Type=Application
Name=电源菜单
Exec=sh -c "pkill -USR1 -f /usr/local/bin/hw_buttons.py || exec xfce4-session-logout"
Icon=xfsm-shutdown
Terminal=false
Categories=System;
DESK

    cat >/usr/local/bin/start-gui <<"GUISH"
#!/bin/sh
export DISPLAY=:0
export HOME=/root
export LANG=zh_CN.UTF-8
export LC_ALL=zh_CN.UTF-8
export LANGUAGE=zh_CN:zh
export MUSL_LOCPATH=/usr/share/i18n/locales/musl
export XDG_RUNTIME_DIR=/tmp/runtime-root
mkdir -p "$XDG_RUNTIME_DIR"
chmod 700 "$XDG_RUNTIME_DIR"
mkdir -p /run/dbus
[ -S /run/dbus/system_bus_socket ] || dbus-daemon --system --fork 2>/dev/null || true
cd /root 2>/dev/null || true
exec xinit /usr/bin/startxfce4 -- :0 -keeptty -nolisten tcp vt1
GUISH
    chmod +x /usr/local/bin/start-gui

    # Bundle compiled SM8150/m1973 kernel modules (kept compact for /dev/sda14!)
    if [ -d /kmods/lib/modules ]; then
      mkdir -p /lib/modules
      for kv in /kmods/lib/modules/*; do
        [ -d "$kv" ] || continue
        kver="$(basename "$kv")"
        dst="/lib/modules/$kver"
        mkdir -p "$dst"
        # Copy module metadata first
        cp -a "$kv"/modules.* "$dst/" 2>/dev/null || true
        # Copy ALL modules only if small, else keep transitive closure of SM8150/m1973 drivers via Python
        if [ -d "$kv/kernel" ]; then
          mkdir -p "$dst/kernel"
          python3 - "$kv" "$dst" <<'MODPY'
import os, shutil, sys
kv, dst = sys.argv[1], sys.argv[2]
dep = {}
with open(os.path.join(kv, "modules.dep"), "r") as f:
    for line in f:
        if ":" not in line:
            continue
        k, v = line.strip().split(":", 1)
        dep[k.strip()] = [x for x in v.strip().split() if x]

roots = (
    "msm.ko", "panel-samsung-sofef00.ko", "dispcc-sm8250.ko",
    "qcom-refgen-regulator.ko", "qcom_q6v5_pas.ko", "qcom_q6v5_mss.ko",
    "qcom_q6v5_adsp.ko", "ath10k_snoc.ko", "ath10k_core.ko",
    "venus-core.ko", "venus-dec.ko", "venus-enc.ko", "videocc-sm8150.ko",
    "aw86927.ko", "leds-qcom-flash.ko", "nxp-nci_i2c.ko", "qcom_battmgr.ko",
    "typec_qcom_pmic.ko", "qcom_usb_vbus-regulator.ko",
    "exfat.ko", "ntfs3.ko", "uas.ko", "fuse.ko", "btrfs.ko", "cifs.ko",
    "snd-usb-audio.ko", "snd-soc-cs35l41-spi.ko", "snd-soc-cs35l41-i2c.ko",
    "uvcvideo.ko", "r8152.ko", "ax88179_178a.ko", "cdc_ether.ko", "cdc_ncm.ko",
    "cdc-acm.ko", "cp210x.ko", "ftdi_sio.ko",
    "hid-multitouch.ko", "hid-logitech.ko", "hid-logitech-dj.ko",
    "hid-logitech-hidpp.ko", "hid-playstation.ko",
)
want = set()
stack = [k for k in dep if any(k.endswith("/" + r) or k == r for r in roots)]
while stack:
    cur = stack.pop()
    if cur in want:
        continue
    want.add(cur)
    for d in dep.get(cur, ()):
        if d not in want:
            stack.append(d)

total = 0
for rel in sorted(want):
    src = os.path.join(kv, rel)
    out = os.path.join(dst, rel)
    if os.path.exists(src):
        os.makedirs(os.path.dirname(out), exist_ok=True)
        shutil.copy2(src, out)
        total += os.path.getsize(src)
print(f"Copied {len(want)} closure modules ({total/1048576:.2f} MiB raw)")
MODPY
        fi
        # Also run depmod inside stage if kmod exists, else copy existing modules.dep
        if command -v depmod >/dev/null 2>&1; then
          depmod -b / "$kver" 2>/dev/null || true
        fi
        echo "Bundled kernel modules for $kver: $(du -sh "$dst" | awk "{print \$1}")"
      done
    fi

    # Clean caches, docs, pyc, and build SquashFS
    rm -rf /var/cache/apk/* /usr/share/man/* /usr/share/doc/* /usr/share/gtk-doc/*
    find /usr/lib -name "__pycache__" -exec rm -rf {} + 2>/dev/null || true

    mkdir -p /tmp/sqfs_stage
    for d in bin etc home lib root sbin usr var; do
      [ -e "/$d" ] && cp -a "/$d" /tmp/sqfs_stage/
    done
    mkdir -p /tmp/sqfs_stage/dev /tmp/sqfs_stage/proc /tmp/sqfs_stage/sys /tmp/sqfs_stage/run /tmp/sqfs_stage/tmp /tmp/sqfs_stage/mnt
    test -d /tmp/sqfs_stage/dev && test -d /tmp/sqfs_stage/proc && test -d /tmp/sqfs_stage/sys && test -d /tmp/sqfs_stage/mnt
    # Remove squashfs-tools from final image stage? Keep minimal.
    rm -f /out/m1973-lite.sqfs
    if [ "$SQFS_COMP" = "xz" ]; then
      mksquashfs /tmp/sqfs_stage /out/m1973-lite.sqfs -comp xz -b 1M -Xdict-size 100% -no-exports -no-xattrs -all-root
    else
      mksquashfs /tmp/sqfs_stage /out/m1973-lite.sqfs -comp zstd -Xcompression-level 19 -b 1M -no-exports -no-xattrs -all-root
    fi
    ls -lh /out/m1973-lite.sqfs
    sha256sum /out/m1973-lite.sqfs > /out/m1973-lite.sqfs.sha256
    cat /out/m1973-lite.sqfs.sha256
  '
