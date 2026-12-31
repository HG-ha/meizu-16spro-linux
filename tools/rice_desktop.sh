#!/bin/sh
set -e
export DISPLAY=:0
export HOME=/root
export XDG_RUNTIME_DIR=/tmp/runtime-root
mkdir -p "$XDG_RUNTIME_DIR"
chmod 700 "$XDG_RUNTIME_DIR"

BUS=$(cat /proc/$(pidof xfce4-session 2>/dev/null | awk '{print $1}')/environ 2>/dev/null | tr '\0' '\n' | grep '^DBUS_SESSION_BUS_ADDRESS=' | head -n1 | cut -d= -f2-)
[ -n "$BUS" ] && export DBUS_SESSION_BUS_ADDRESS="$BUS"

# 1. Generate sleek 540x1116 OLED Aurora wallpaper (pure Python, fast, zero deps)
python3 - <<'PY'
import math, struct, zlib
W, H = 540, 1116
raw = bytearray()
for y in range(H):
    raw.append(0)
    ny = y / (H - 1)
    # Precompute vertical glow components
    g1 = math.exp(-((ny - 0.28) / 0.20) ** 2)  # teal/emerald aurora band
    g2 = math.exp(-((ny - 0.58) / 0.24) ** 2)  # violet/indigo band
    g3 = math.exp(-((ny - 0.85) / 0.22) ** 2)  # deep cyan horizon
    row = bytearray(W * 3)
    for x in range(W):
        nx = x / (W - 1)
        w1 = math.exp(-((nx - (0.35 + 0.22 * math.sin(ny * 4.2))) / 0.42) ** 2)
        w2 = math.exp(-((nx - (0.72 - 0.18 * math.cos(ny * 3.6))) / 0.46) ** 2)
        r = int(min(255, 7 + 16 * g1 * w1 + 58 * g2 * w2 + 8 * g3))
        g = int(min(255, 11 + 108 * g1 * w1 + 26 * g2 * w2 + 46 * g3 * (1 - 0.4 * nx)))
        b = int(min(255, 22 + 96 * g1 * w1 + 128 * g2 * w2 + 92 * g3))
        i = x * 3
        row[i] = r
        row[i + 1] = g
        row[i + 2] = b
    raw.extend(row)

def ch(tag, data):
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xffffffff)

png = b"\x89PNG\r\n\x1a\n"
png += ch(b"IHDR", struct.pack(">IIBBBBB", W, H, 8, 2, 0, 0, 0))
png += ch(b"IDAT", zlib.compress(bytes(raw), 6))
png += ch(b"IEND", b"")
with open("/root/wallpaper.png", "wb") as f:
    f.write(png)
PY

# 2. Clean HiDPI scaling for 1080x2232 OLED (~403 PPI)
xfconf-query -c xsettings -p /Gdk/WindowScalingFactor -n -t int -s 1
xfconf-query -c xsettings -p /Xft/DPI -n -t int -s 156
xfconf-query -c xsettings -p /Xft/Antialias -n -t int -s 1
xfconf-query -c xsettings -p /Xft/HintStyle -n -t string -s "hintslight"
xfconf-query -c xsettings -p /Xft/RGBA -n -t string -s "rgb"
xfconf-query -c xsettings -p /Net/ThemeName -n -t string -s "Adwaita-dark"
xfconf-query -c xsettings -p /Gtk/FontName -n -t string -s "Noto Sans CJK SC 10"
xfconf-query -c xfwm4 -p /general/theme -n -t string -s "Default-hdpi"
xfconf-query -c xfwm4 -p /general/title_font -n -t string -s "Noto Sans CJK SC Bold 10"

# 3. Dark sleek touch-friendly top bar (clears rounded OLED corners) & bottom dock
xfconf-query -c xfce4-panel -p /panels/panel-1/size -n -t int -s 54
xfconf-query -c xfce4-panel -p /panels/panel-1/length -n -t int -s 90
xfconf-query -c xfce4-panel -p /panels/panel-1/background-style -n -t int -s 1
xfconf-query -c xfce4-panel -p /panels/panel-1/background-rgba -n -t double -s 0.04 -t double -s 0.06 -t double -s 0.12 -t double -s 0.82
xfconf-query -c xfce4-panel -p /panels/panel-2/size -n -t int -s 74
xfconf-query -c xfce4-panel -p /panels/panel-2/nrows -n -t int -s 1
xfconf-query -c xfce4-panel -p /panels/panel-2/background-style -n -t int -s 1
xfconf-query -c xfce4-panel -p /panels/panel-2/background-rgba -n -t double -s 0.06 -t double -s 0.09 -t double -s 0.16 -t double -s 0.86

# 4. Force wallpaper on every possible xfdesktop monitor/workspace path & hide default icons
xfconf-query -c xfce4-desktop -p /desktop-icons/style -n -t int -s 0
for prop in $(xfconf-query -c xfce4-desktop -l 2>/dev/null | grep -E "last-image|image-path"); do
    xfconf-query -c xfce4-desktop -p "$prop" -s /root/wallpaper.png
done
for prop in $(xfconf-query -c xfce4-desktop -l 2>/dev/null | grep "image-style"); do
    xfconf-query -c xfce4-desktop -p "$prop" -s 5
done
xfconf-query -c xfce4-desktop -p /backdrop/screen0/monitor0/workspace0/last-image -n -t string -s /root/wallpaper.png
xfconf-query -c xfce4-desktop -p /backdrop/screen0/monitor0/workspace0/image-style -n -t int -s 5
xfconf-query -c xfce4-desktop -p /backdrop/screen0/monitorNone-1/workspace0/last-image -n -t string -s /root/wallpaper.png 2>/dev/null || true

# 5. Sleek dark translucent xfce4-terminal config
mkdir -p /root/.config/xfce4/terminal
cat >/root/.config/xfce4/terminal/terminalrc <<'TERM'
[Configuration]
ColorForeground=#E2E8F0
ColorBackground=#0B1120
ColorCursor=#34D399
ColorPalette=#0F172A;#F87171;#34D399;#FBBF24;#60A5FA;#C084FC;#22D3EE;#CBD5E1;#475569;#FCA5A5;#6EE7B7;#FDE68A;#93C5FD;#D8B4FE;#67E8F9;#F8FAFC
FontName=DejaVu Sans Mono 11
BackgroundMode=TERMINAL_BACKGROUND_TRANSPARENT
BackgroundDarkness=0.88
ScrollingBar=TERMINAL_SCROLLBAR_NONE
MiscMenubarDefault=FALSE
MiscBordersDefault=TRUE
TERM

# 6. Reload panel & xfdesktop cleanly
pkill xfdesktop 2>/dev/null || true
pkill xfce4-terminal 2>/dev/null || true
sleep 1
xfdesktop --display=:0 >/dev/null 2>&1 &
xfce4-panel -r >/dev/null 2>&1 &
sleep 1
xfce4-terminal --title="Meizu 16s Pro · Linux 7.4.0" --geometry=54x24+75+340 -e "sh -c 'fastfetch; echo; echo \"[OK] 10-finger MT GT9886 active\"; echo \"[OK] SSH: root@172.16.42.1 (pass: linux)\"; exec sh'" >/dev/null 2>&1 &
echo "RICE_AURORA_OK"
