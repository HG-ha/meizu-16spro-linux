#!/usr/bin/env bash
set -euo pipefail

export PATH="/Applications/Docker.app/Contents/Resources/bin:/opt/homebrew/bin:$PATH"
REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$REPO_DIR/rootfs"

# Customizable system branding metadata
OS_AUTHOR="${OS_AUTHOR:-HG-ha}"
OS_NAME="${OS_NAME:-Meizu 16s Pro Linux}"
OS_VERSION="${OS_VERSION:-7.4-m1973.1}"
OS_REPO="${OS_REPO:-https://github.com/HG-ha/meizu-16spro-linux}"
OS_HOST="${OS_HOST:-meizu-16spro}"

docker run --rm --platform linux/arm64 \
  -e OS_AUTHOR="$OS_AUTHOR" \
  -e OS_NAME="$OS_NAME" \
  -e OS_VERSION="$OS_VERSION" \
  -e OS_REPO="$OS_REPO" \
  -e OS_HOST="$OS_HOST" \
  -v "$REPO_DIR/rootfs:/out" \
  -v "$REPO_DIR/tools:/tools:ro" \
  -v "$REPO_DIR/docs/assets:/assets:ro" \
  alpine:latest sh -euxc '
    apk update
    apk add --no-cache \
      openrc alpine-base eudev dbus \
      xorg-server xf86-video-fbdev xf86-input-libinput xinit \
      xfce4 xfce4-terminal \
      onboard xdotool py3-gobject3 \
      chromium chromium-lang \
      networkmanager networkmanager-cli networkmanager-wifi networkmanager-tui network-manager-applet networkmanager-lang \
      wpa_supplicant wireless-regdb iw qrtr rmtfs tqftpserv zstd \
      linux-firmware-ath10k linux-firmware-qca \
      bluez blueman blueman-lang \
      pipewire wireplumber pipewire-pulse pavucontrol pavucontrol-lang xfce4-pulseaudio-plugin \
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
      iproute2 iptables docker-cli

    # Prune non-zh/en translations to save RAM in tmpfs rootfs
    if [ -d /usr/share/locale ]; then
      for d in /usr/share/locale/*; do
        bn="$(basename "$d")"
        case "$bn" in
          zh*|en*) ;;
          *) rm -rf "$d" ;;
        esac
      done
    fi

    # Default locale: Simplified Chinese (zh_CN.UTF-8) & CST timezone (Asia/Shanghai)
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

    # Custom OS branding (keep ID=alpine so apk/tooling remain 100% compatible)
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
VARIANT="Bare-Metal ARM64 Mainline"
VARIANT_ID="m1973-mainline"
AUTHOR="$OS_AUTHOR"
DEVICE="Meizu 16s Pro (m1973 / SM8150-AC)"
OSREL

    cat >/etc/lsb-release <<LSBREL
DISTRIB_ID="$OS_NAME"
DISTRIB_RELEASE="$OS_VERSION"
DISTRIB_CODENAME="m1973"
DISTRIB_DESCRIPTION="$OS_NAME by $OS_AUTHOR (Mainline Linux 7.4 · Alpine 3.25)"
LSBREL

    cat >/etc/motd <<MOTD
  __  __      _           ___  ____
 |  \/  | ___(_)_____   _/ _ \/ ___|
 | |\/| |/ _ \ |_  / | | | | | \___ \\
 | |  | |  __/ |/ /| |_| | |_| |___) |
 |_|  |_|\___|_/___|\__,_|\___/|____/
  Meizu 16s Pro (m1973 / SM8150-AC) · Bare-Metal Mainline Linux 7.4
  Author : $OS_AUTHOR
  Repo   : $OS_REPO
  Base   : Alpine Linux 3.25.1 (aarch64, apk main + community)
  Tools  : fastfetch | toggle_osk.sh | gt9886_touch.py | hw_buttons.py
MOTD

    cat >/etc/issue <<ISSUE
$OS_NAME ($OS_VERSION) · Kernel \r · By $OS_AUTHOR
$OS_REPO
ISSUE

    # Configure custom branding inside fastfetch (portrait-friendly small logo)
    mkdir -p /root/.config/fastfetch
    cat >/root/.config/fastfetch/config.jsonc <<FFCFG
{
  "\$schema": "https://github.com/fastfetch-cli/fastfetch/raw/dev/doc/json_schema.json",
  "logo": {
    "type": "small",
    "padding": { "top": 1, "right": 2 }
  },
  "modules": [
    "title",
    "separator",
    { "type": "custom", "key": "System", "format": "$OS_NAME" },
    { "type": "custom", "key": "Version", "format": "$OS_VERSION" },
    { "type": "custom", "key": "Author", "format": "$OS_AUTHOR" },
    { "type": "custom", "key": "Device", "format": "Meizu 16s Pro (m1973)" },
    "kernel",
    "uptime",
    "packages",
    "shell",
    { "type": "custom", "key": "Display", "format": "1080x2232 AMOLED" },
    { "type": "custom", "key": "Touch", "format": "GT9886 10-finger MT" },
    "cpu",
    "memory",
    { "type": "custom", "key": "Repo", "format": "HG-ha/meizu-16spro-linux" },
    "break",
    "colors"
  ]
}
FFCFG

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

    # Copy device tooling
    cp /tools/gt9886_touch.py /usr/local/bin/gt9886_touch.py
    cp /tools/toggle_osk.sh /usr/local/bin/toggle_osk.sh
    cp /tools/hw_buttons.py /usr/local/bin/hw_buttons.py
    cp /tools/gen_wallpaper.py /usr/local/bin/gen_wallpaper.py
    cp /tools/extract_firmware.sh /usr/local/bin/extract_firmware.sh
    cp /tools/start_services.sh /usr/local/bin/start_services.sh
    cp /tools/rice_desktop.sh /usr/local/bin/rice_desktop.sh
    cp /tools/wifi_settings.sh /usr/local/bin/wifi_settings.sh
    cp /tools/m1973_kbd.py /usr/local/bin/m1973_kbd.py
    mkdir -p /usr/local/share
    [ -f /tools/m1973_pinyin.json.gz ] && cp -f /tools/m1973_pinyin.json.gz /usr/local/share/m1973_pinyin.json.gz
    chmod +x /usr/local/bin/gt9886_touch.py /usr/local/bin/toggle_osk.sh /usr/local/bin/hw_buttons.py /usr/local/bin/gen_wallpaper.py /usr/local/bin/extract_firmware.sh /usr/local/bin/start_services.sh /usr/local/bin/rice_desktop.sh /usr/local/bin/wifi_settings.sh /usr/local/bin/m1973_kbd.py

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

    # Convenience settings shortcuts in Applications menu / App Finder
    cat >/usr/share/applications/m1973-wifi.desktop <<DESK
[Desktop Entry]
Version=1.0
Type=Application
Name=Wi-Fi & 网络设置
Name[zh_CN]=Wi-Fi 与网络设置
Comment=管理 Wi-Fi 与网络连接 (NetworkManager)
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
Name[zh_CN]=蓝牙设备
Comment=配对和管理蓝牙设备 (Blueman)
Exec=blueman-manager
Icon=bluetooth
Terminal=false
Categories=Settings;HardwareSettings;
DESK

    cat >/usr/share/applications/m1973-sound.desktop <<DESK
[Desktop Entry]
Version=1.0
Type=Application
Name=声音与音量
Name[zh_CN]=声音与音量控制
Comment=音频输入输出与音量管理 (PulseAudio/PipeWire)
Exec=pavucontrol
Icon=audio-volume-high
Terminal=false
Categories=Settings;AudioVideo;
DESK

    # NetworkManager configuration: use wpa_supplicant, do not touch usb0 gadget!
    mkdir -p /etc/NetworkManager/conf.d
    cat >/etc/NetworkManager/conf.d/10-m1973.conf <<NMCFG
[main]
plugins=keyfile

[device]
wifi.backend=wpa_supplicant

[keyfile]
unmanaged-devices=interface-name:usb0
NMCFG

    # Desktop entries for Keyboard toggle & Power Menu
    mkdir -p /usr/share/applications
    cat >/usr/share/applications/m1973-keyboard.desktop <<DESK
[Desktop Entry]
Version=1.0
Type=Application
Name=Keyboard
Name[zh_CN]=触控键盘
Comment=Toggle Onboard touch keyboard
Exec=/usr/local/bin/toggle_osk.sh
Icon=input-keyboard
Terminal=false
Categories=Utility;
DESK

    cat >/usr/share/applications/m1973-power.desktop <<DESK
[Desktop Entry]
Version=1.0
Type=Application
Name=Power
Name[zh_CN]=电源菜单
Comment=Power, Sleep, Reboot and Shutdown menu
Exec=sh -c "pkill -USR1 -f /usr/local/bin/hw_buttons.py || exec xfce4-session-logout"
Icon=system-shutdown
Terminal=false
Categories=System;
DESK

    # Default browser wrapper for bare-metal ARM64 root + simple-fb (Chromium 403-PPI smartphone scale)
    cat >/usr/local/bin/chrome <<"CHSH"
#!/bin/sh
export LANG=zh_CN.UTF-8
export LC_ALL=zh_CN.UTF-8
export LANGUAGE=zh_CN:zh
exec /usr/bin/chromium \
  --no-sandbox \
  --test-type \
  --disable-gpu \
  --disable-software-rasterizer \
  --disable-dev-shm-usage \
  --ozone-platform=x11 \
  --force-device-scale-factor=2.25 \
  --window-size=440,800 \
  --window-position=20,108 \
  --lang=zh-CN \
  "$@"
CHSH
    chmod +x /usr/local/bin/chrome

    cat >/usr/share/applications/m1973-chrome.desktop <<DESK
[Desktop Entry]
Version=1.0
Type=Application
Name=Chromium
Name[zh_CN]=Chrome 浏览器
Comment=Chromium Web Browser (Meizu 16s Pro)
Exec=/usr/local/bin/chrome %U
Icon=chromium
Terminal=false
Categories=Network;WebBrowser;
MimeType=text/html;text/xml;application/xhtml+xml;x-scheme-handler/http;x-scheme-handler/https;
DESK
    # Ensure stock chromium.desktop also uses our --no-sandbox bare-metal wrapper
    if [ -f /usr/share/applications/chromium.desktop ]; then
      sed -i "s|^Exec=/usr/bin/chromium|Exec=/usr/local/bin/chrome|g" /usr/share/applications/chromium.desktop
      sed -i "s|^Exec=chromium|Exec=/usr/local/bin/chrome|g" /usr/share/applications/chromium.desktop
    fi
    # Set default XFCE WebBrowser helper to /usr/local/bin/chrome
    mkdir -p /root/.config/xfce4/helpers
    cat >/root/.config/xfce4/helpers.rc <<HLP
WebBrowser=custom-WebBrowser
HLP
    cat >/root/.config/xfce4/helpers/custom-WebBrowser.desktop <<HLPD
[Desktop Entry]
Type=X-XFCE-Helper
Name=Chrome 浏览器
Icon=chromium
X-XFCE-Binaries=/usr/local/bin/chrome;
X-XFCE-Category=WebBrowser
X-XFCE-Commands=/usr/local/bin/chrome;
X-XFCE-CommandsWithParameter=/usr/local/bin/chrome "%s";
HLPD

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

    rm -rf /var/cache/apk/*
    tar -czf /out/alpine-m1973-gui.tar.gz -C / bin etc home lib root sbin usr var
    du -sh /out/alpine-m1973-gui.tar.gz
  '
