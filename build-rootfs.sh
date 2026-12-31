#!/usr/bin/env bash
set -euo pipefail

export PATH="/Applications/Docker.app/Contents/Resources/bin:/opt/homebrew/bin:$PATH"
REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$REPO_DIR/rootfs"

docker run --rm --platform linux/arm64 \
  -v "$REPO_DIR/rootfs:/out" \
  alpine:latest sh -euxc '
    apk update
    apk add --no-cache \
      openrc alpine-base eudev dbus \
      xorg-server xf86-video-fbdev xf86-input-libinput xinit \
      xfce4 xfce4-terminal \
      font-dejavu font-noto-cjk \
      openssh bash sudo curl wget git python3 htop fastfetch nano \
      iproute2 iptables docker-cli

    echo "m1973-linux" > /etc/hostname
    echo "root:linux" | chpasswd
    sed -i "s/^#*PermitRootLogin.*/PermitRootLogin yes/" /etc/ssh/sshd_config
    sed -i "s/^#*PasswordAuthentication.*/PasswordAuthentication yes/" /etc/ssh/sshd_config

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

    cat >/usr/local/bin/start-gui <<"GUISH"
#!/bin/sh
export DISPLAY=:0
export HOME=/root
export XDG_RUNTIME_DIR=/tmp/runtime-root
mkdir -p "$XDG_RUNTIME_DIR"
chmod 700 "$XDG_RUNTIME_DIR"
mkdir -p /run/dbus
[ -S /run/dbus/system_bus_socket ] || dbus-daemon --system --fork 2>/dev/null || true
exec xinit /usr/bin/startxfce4 -- :0 -keeptty -nolisten tcp vt1
GUISH
    chmod +x /usr/local/bin/start-gui

    rm -rf /var/cache/apk/*
    tar -czf /out/alpine-m1973-gui.tar.gz -C / bin etc home lib root sbin usr var
    du -sh /out/alpine-m1973-gui.tar.gz
  '
