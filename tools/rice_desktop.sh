#!/bin/sh
set -e
export DISPLAY=:0
export HOME=/root
export XDG_RUNTIME_DIR=/tmp/runtime-root
export LANG="${LANG:-zh_CN.UTF-8}"
export LC_ALL="${LC_ALL:-zh_CN.UTF-8}"
export LANGUAGE="${LANGUAGE:-zh_CN:zh}"
mkdir -p "$XDG_RUNTIME_DIR"
chmod 700 "$XDG_RUNTIME_DIR"

OS_AUTHOR="${OS_AUTHOR:-HG-ha}"
OS_NAME="${OS_NAME:-Meizu 16s Pro Linux}"
OS_VERSION="${OS_VERSION:-7.4-m1973.1}"
OS_REPO="${OS_REPO:-https://github.com/HG-ha/meizu-16spro-linux}"
OS_HOST="${OS_HOST:-meizu-16spro}"

CUR_HOST=$(hostname 2>/dev/null || true)
if [ -z "$CUR_HOST" ] || [ "$CUR_HOST" = "(none)" ] || [ "$CUR_HOST" = "localhost" ]; then
    hostname "$OS_HOST" 2>/dev/null || true
fi

XPID=$(pidof xfce4-session 2>/dev/null | awk '{print $1}')
if [ -n "$XPID" ] && [ -r "/proc/$XPID/environ" ]; then
    BUS=$(tr '\0' '\n' < "/proc/$XPID/environ" | grep '^DBUS_SESSION_BUS_ADDRESS=' | head -n1 | cut -d= -f2-)
    [ -n "$BUS" ] && export DBUS_SESSION_BUS_ADDRESS="$BUS"
fi

# 1. Custom system branding & restrained monochrome graphite fastfetch config (no rainbow dots!)
mkdir -p /root/.config/fastfetch
cat >/root/.config/fastfetch/config.jsonc <<FFCFG
{
  "\$schema": "https://github.com/fastfetch-cli/fastfetch/raw/dev/doc/json_schema.json",
  "logo": {
    "type": "small",
    "padding": { "top": 1, "left": 1, "right": 2 },
    "color": { "1": "bright_black", "2": "white" }
  },
  "display": {
    "separator": "  ",
    "color": {
      "keys": "bright_black",
      "title": "white",
      "separator": "bright_black"
    },
    "key": {
      "width": 10
    }
  },
  "modules": [
    "title",
    { "type": "separator", "string": "─" },
    { "type": "custom", "key": "系统", "format": "$OS_NAME" },
    { "type": "custom", "key": "版本", "format": "$OS_VERSION" },
    { "type": "custom", "key": "作者", "format": "$OS_AUTHOR" },
    { "type": "custom", "key": "机型", "format": "魅族 16s Pro (m1973)" },
    { "type": "kernel", "key": "内核" },
    { "type": "uptime", "key": "运行" },
    { "type": "packages", "key": "软件" },
    { "type": "shell", "key": "终端" },
    { "type": "custom", "key": "屏幕", "format": "1080×2232 AMOLED" },
    { "type": "custom", "key": "触控", "format": "GT9886 十指多点 + 手势" },
    { "type": "cpu", "key": "芯片" },
    { "type": "memory", "key": "内存" },
    { "type": "locale", "key": "语言" },
    { "type": "custom", "key": "仓库", "format": "HG-ha/meizu-16spro-linux" }
  ]
}
FFCFG

# 2. Curated gallery wallpaper (Style 6: 极夜水墨孤峰) — prefer compressed JPEG (90% smaller!)
if [ -s /usr/share/backgrounds/meizu/wallpaper-portrait.jpg ]; then
    cp -f /usr/share/backgrounds/meizu/wallpaper-portrait.jpg /root/wallpaper.jpg
    WALLPAPER_PATH=/root/wallpaper.jpg
elif [ -s /usr/share/backgrounds/meizu/wallpaper-portrait.png ]; then
    cp -f /usr/share/backgrounds/meizu/wallpaper-portrait.png /root/wallpaper.png
    WALLPAPER_PATH=/root/wallpaper.png
elif [ -s /root/wallpaper.jpg ]; then
    WALLPAPER_PATH=/root/wallpaper.jpg
elif [ -s /root/wallpaper.png ]; then
    WALLPAPER_PATH=/root/wallpaper.png
elif [ -x /usr/local/bin/gen_wallpaper.py ] && OS_AUTHOR="$OS_AUTHOR" OS_VERSION="$OS_VERSION" python3 /usr/local/bin/gen_wallpaper.py /root/wallpaper.png; then
    WALLPAPER_PATH=/root/wallpaper.png
else
    WALLPAPER_PATH=/root/wallpaper.png
fi

# 2.5. Cohesive monochrome industrial SVG icon set (Neon Leica / Braun "玄墨 · 石墨" system)
ICON_DIR="/usr/share/icons/meizu-ink"
mkdir -p "$ICON_DIR"
python3 - <<'PY'
import os

ICON_DIR = "/usr/share/icons/meizu-ink"
FG = "#ECEBE6"
ACCENT = "#C84B31"
MUTED = "#A6A5A0"

ICONS = {
    "apps.svg": f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" fill="{FG}">
  <rect x="7" y="7" width="6.5" height="6.5" rx="1.6"/>
  <rect x="18.5" y="7" width="6.5" height="6.5" rx="1.6"/>
  <rect x="7" y="18.5" width="6.5" height="6.5" rx="1.6"/>
  <rect x="18.5" y="18.5" width="6.5" height="6.5" rx="1.6" fill="{MUTED}"/>
</svg>''',

    "terminal.svg": f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" fill="none" stroke="{FG}" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
  <rect x="5" y="7" width="22" height="18" rx="3.5"/>
  <polyline points="10.5,13 14,16 10.5,19"/>
  <line x1="16.5" y1="19" x2="21.5" y2="19"/>
</svg>''',

    "files.svg": f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" fill="none" stroke="{FG}" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
  <path d="M5.5 10.5A2.5 2.5 0 0 1 8 8h4.8l2.2 2.4H24a2.5 2.5 0 0 1 2.5 2.5v9.1A2.5 2.5 0 0 1 24 24.5H8A2.5 2.5 0 0 1 5.5 22z"/>
</svg>''',

    "browser.svg": f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" fill="none" stroke="{FG}" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
  <circle cx="16" cy="16" r="10"/>
  <ellipse cx="16" cy="16" rx="4.4" ry="10"/>
  <line x1="6.5" y1="16" x2="25.5" y2="16"/>
</svg>''',

    "keyboard.svg": f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" fill="none" stroke="{FG}" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
  <rect x="4.5" y="8.5" width="23" height="15" rx="3"/>
  <line x1="9" y1="13" x2="10.2" y2="13"/>
  <line x1="13.5" y1="13" x2="14.7" y2="13"/>
  <line x1="18" y1="13" x2="19.2" y2="13"/>
  <line x1="22.5" y1="13" x2="23.2" y2="13"/>
  <line x1="11" y1="19" x2="21" y2="19"/>
</svg>''',

    "power.svg": f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" fill="none" stroke-width="1.9" stroke-linecap="round">
  <path d="M11.2 9.4A8.8 8.8 0 1 0 20.8 9.4" stroke="{FG}"/>
  <line x1="16" y1="6.2" x2="16" y2="15" stroke="{ACCENT}"/>
</svg>''',
}

for name, svg in ICONS.items():
    with open(os.path.join(ICON_DIR, name), "w", encoding="utf-8") as f:
        f.write(svg + "\n")
PY

# 3. Custom HiDPI graphite xfwm4 window theme (anti-aliased geometric — □ × glyphs, no candy dots!)
python3 - <<'PY'
import math, os

THEME_DIR = "/usr/share/themes/Meizu-OLED-Dark/xfwm4"
os.makedirs(THEME_DIR, exist_ok=True)

with open(os.path.join(THEME_DIR, "themerc"), "w", encoding="utf-8") as f:
    f.write(
        "active_text_color=#ECEBE6\n"
        "inactive_text_color=#666661\n"
        "active_text_shadow_color=#000000\n"
        "inactive_text_shadow_color=#000000\n"
        "title_shadow_active=false\n"
        "title_shadow_inactive=false\n"
        "full_width_title=true\n"
        "title_alignment=center\n"
        "title_horizontal_offset=0\n"
        "title_vertical_offset_active=0\n"
        "title_vertical_offset_inactive=0\n"
        "button_layout=|HMC\n"
        "button_offset=10\n"
        "button_spacing=4\n"
        "maximized_offset=0\n"
        "show_app_icon=false\n"
        "shadow_delta_height=0\n"
        "shadow_delta_width=0\n"
        "shadow_delta_x=0\n"
        "shadow_delta_y=0\n"
        "shadow_opacity=0\n"
    )

def hex_to_rgb(h):
    h = h.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16))

def rgb_to_hex(rgb):
    return "#%02X%02X%02X" % rgb

def blend(c1, c2, t):
    return (
        int(c1[0] + (c2[0] - c1[0]) * t + 0.5),
        int(c1[1] + (c2[1] - c1[1]) * t + 0.5),
        int(c1[2] + (c2[2] - c1[2]) * t + 0.5),
    )

def write_xpm(name, w, h, palette, rows):
    lines = [
        "/* XPM */",
        "static char * xpm_img[] = {",
        f'"{w} {h} {len(palette)} 1",',
    ]
    for ch_sym, color in palette:
        lines.append(f'"{ch_sym} c {color}",')
    for idx, r in enumerate(rows):
        comma = "," if idx < len(rows) - 1 else ""
        lines.append(f'"{r}"{comma}')
    lines.append("};")
    with open(os.path.join(THEME_DIR, name + ".xpm"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")

H_TITLE = 52
STYLES = {
    "active":   ("#121214", "#28282C", "#1C1C20"),
    "inactive": ("#0B0B0C", "#1A1A1D", "#141416"),
}

for st, (bg, rim, sep) in STYLES.items():
    pal = [("b", bg), ("r", rim), ("s", sep)]
    t_rows = ["r"] + ["b"] * (H_TITLE - 2) + ["s"]
    for i in range(1, 6):
        write_xpm(f"title-{i}-{st}", 1, H_TITLE, pal, t_rows)
    tl_rows = ["rrrr"] + ["rbbb"] * (H_TITLE - 2) + ["rsss"]
    tr_rows = ["rrrr"] + ["bbbr"] * (H_TITLE - 2) + ["sssr"]
    write_xpm(f"top-left-{st}", 4, H_TITLE, pal, tl_rows)
    write_xpm(f"top-right-{st}", 4, H_TITLE, pal, tr_rows)
    write_xpm(f"left-{st}", 2, 1, pal, ["rb"])
    write_xpm(f"right-{st}", 2, 1, pal, ["br"])
    write_xpm(f"bottom-{st}", 1, 2, pal, ["b", "r"])
    write_xpm(f"bottom-left-{st}", 4, 4, pal, ["rbbb", "rbbb", "rbbb", "rrrr"])
    write_xpm(f"bottom-right-{st}", 4, 4, pal, ["bbbr", "bbbr", "bbbr", "rrrr"])

BW, BH = 46, H_TITLE
CX, CY = (BW - 1) / 2.0, (BH - 1) / 2.0

def seg_dist(px, py, x1, y1, x2, y2):
    dx, dy = x2 - x1, y2 - y1
    l2 = dx * dx + dy * dy
    if l2 == 0.0:
        return math.hypot(px - x1, py - y1)
    t = max(0.0, min(1.0, ((px - x1) * dx + (py - y1) * dy) / l2))
    return math.hypot(px - (x1 + t * dx), py - (y1 + t * dy))

def glyph_dist(kind, x, y):
    r = 7.0
    if kind == "hide":
        return seg_dist(x, y, CX - r, CY + 1.0, CX + r, CY + 1.0)
    if kind in ("maximize", "maximize-toggled"):
        return min(
            seg_dist(x, y, CX - r, CY - r, CX + r, CY - r),
            seg_dist(x, y, CX + r, CY - r, CX + r, CY + r),
            seg_dist(x, y, CX + r, CY + r, CX - r, CY + r),
            seg_dist(x, y, CX - r, CY + r, CX - r, CY - r),
        )
    return min(
        seg_dist(x, y, CX - r, CY - r, CX + r, CY + r),
        seg_dist(x, y, CX + r, CY - r, CX - r, CY + r),
    )

def write_glyph_btn(name, kind, bg_hex, rim_hex, sep_hex, fg_hex):
    bg_rgb = hex_to_rgb(bg_hex)
    fg_rgb = hex_to_rgb(fg_hex)
    levels = 8
    syms = "01234567"
    pal = [("r", rim_hex), ("s", sep_hex)]
    for k in range(levels):
        pal.append((syms[k], rgb_to_hex(blend(bg_rgb, fg_rgb, k / (levels - 1)))))
    rows = []
    for y in range(BH):
        if y == 0:
            rows.append("r" * BW)
            continue
        if y == BH - 1:
            rows.append("s" * BW)
            continue
        line = []
        for x in range(BW):
            d = glyph_dist(kind, x, y)
            cov = max(0.0, min(1.0, 0.90 + 0.65 - d))
            line.append(syms[int(cov * (levels - 1) + 0.5)])
        rows.append("".join(line))
    write_xpm(name, BW, BH, pal, rows)

BTN_SPECS = {
    "close":            ("#9A9994", "#C84B31", "#E05A3E", "#444441"),
    "maximize":         ("#7C7B76", "#ECEBE6", "#FFFFFF", "#444441"),
    "maximize-toggled": ("#B5B4AE", "#ECEBE6", "#FFFFFF", "#444441"),
    "hide":             ("#7C7B76", "#ECEBE6", "#FFFFFF", "#444441"),
}

bg_a, rim_a, sep_a = STYLES["active"]
bg_i, rim_i, sep_i = STYLES["inactive"]
for btn, (c_act, c_pre, c_prs, c_ina) in BTN_SPECS.items():
    write_glyph_btn(f"{btn}-active",   btn, bg_a, rim_a, sep_a, c_act)
    write_glyph_btn(f"{btn}-prelight", btn, bg_a, rim_a, sep_a, c_pre)
    write_glyph_btn(f"{btn}-pressed",  btn, bg_a, rim_a, sep_a, c_prs)
    write_glyph_btn(f"{btn}-inactive", btn, bg_i, rim_i, sep_i, c_ina)
PY

# 4. Compositor-free pure OLED #000000 "玄墨 · 石墨" GTK3 CSS (zero neon borders, zero blue cast!)
mkdir -p /root/.config/gtk-3.0
cat >/root/.config/gtk-3.0/gtk.css <<'CSS'
window.xfce4-panel,
.xfce4-panel,
.xfce4-panel.background {
    background-color: #000000;
    background-image: none;
    border: none;
    box-shadow: none;
    color: #ECEBE6;
}

.xfce4-panel button,
.xfce4-panel togglebutton {
    background-color: transparent;
    background-image: none;
    color: #ECEBE6;
    border: none;
    border-radius: 14px;
    box-shadow: none;
    margin: 4px 4px;
    padding: 2px 10px;
    text-shadow: none;
    -gtk-icon-shadow: none;
}

.xfce4-panel button:hover,
.xfce4-panel togglebutton:hover {
    background-color: #18181B;
    color: #FFFFFF;
}

.xfce4-panel button:active,
.xfce4-panel togglebutton:active,
.xfce4-panel button:checked,
.xfce4-panel togglebutton:checked {
    background-color: #242428;
    color: #FFFFFF;
}

.xfce4-panel label,
#applicationmenu-button label,
#clock-button label {
    color: #ECEBE6;
    font-weight: 600;
    letter-spacing: 0.4px;
}

#applicationmenu-button,
#clock-button,
.xfce4-panel .tasklist button {
    min-height: 48px;
    padding: 0 14px;
    margin: 10px 4px 6px 4px;
    border-radius: 14px;
    background-color: transparent;
    border: none;
}

#applicationmenu-button {
    margin-left: 72px;
    font-size: 24px;
}

#clock-button {
    margin-right: 72px;
    font-size: 24px;
}

/* Tasklist: matte graphite active surface + subtle 2px warm off-white underline */
.xfce4-panel .tasklist button {
    padding: 0 8px;
    min-width: 56px;
    color: #8C8B86;
}
.xfce4-panel .tasklist button > box,
.xfce4-panel .tasklist button image {
    margin: 0;
    padding: 0;
}
.xfce4-panel .tasklist button:checked,
.xfce4-panel .tasklist button:active {
    background-color: #18181B;
    box-shadow: inset 0 -2px 0 #ECEBE6;
    color: #ECEBE6;
}

/* Bottom Dock: frameless floating monochrome linear icons on true OLED black */
.xfce4-panel .launcher button,
.xfce4-panel .launcher togglebutton {
    min-width: 104px;
    min-height: 82px;
    padding: 8px;
    margin: 14px 14px 32px 14px;
    background-color: transparent;
    border: 1px solid transparent;
    border-radius: 22px;
}

.xfce4-panel .launcher button:hover,
.xfce4-panel .launcher togglebutton:hover {
    background-color: #161619;
    border-color: #242428;
}

.xfce4-panel .launcher button:active,
.xfce4-panel .launcher togglebutton:active {
    background-color: #222226;
    border-color: #34343A;
}

#launcher-20 button:hover,
#launcher-20 button:active {
    background-color: #1E1311;
    border-color: #5C2820;
}

#separator-23 {
    color: #26262A;
    margin: 28px 8px 44px 8px;
    min-width: 1px;
}

VteTerminal,
vte-terminal {
    padding: 16px 18px;
}

menu,
.menu {
    background-color: #101012;
    border: 1px solid #26262A;
    border-radius: 12px;
    color: #ECEBE6;
}
menu menuitem:hover,
.menu menuitem:hover {
    background-color: #1E1E22;
    color: #FFFFFF;
}
CSS

cat >/root/.config/gtk-3.0/settings.ini <<'GTKINI'
[Settings]
gtk-theme-name=Adwaita-dark
gtk-double-click-time=450
gtk-double-click-distance=36
gtk-dnd-drag-threshold=20
gtk-overlay-scrolling=1
gtk-application-prefer-dark-theme=1
GTKINI

# 5. PenTile-AMOLED crisp CJK fontconfig, HiDPI 144 DPI, & 403-PPI touch UX thresholds
mkdir -p /root/.config/fontconfig
cat >/root/.config/fontconfig/fonts.conf <<'FONTCFG'
<?xml version="1.0"?>
<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
<fontconfig>
  <match target="font">
    <edit name="antialias" mode="assign"><bool>true</bool></edit>
    <edit name="hinting" mode="assign"><bool>true</bool></edit>
    <edit name="hintstyle" mode="assign"><const>hintslight</const></edit>
    <edit name="rgba" mode="assign"><const>none</const></edit>
    <edit name="lcdfilter" mode="assign"><const>lcddefault</const></edit>
  </match>
  <alias>
    <family>sans-serif</family>
    <prefer>
      <family>Noto Sans CJK SC</family>
      <family>DejaVu Sans</family>
    </prefer>
  </alias>
  <alias>
    <family>monospace</family>
    <prefer>
      <family>DejaVu Sans Mono</family>
      <family>Noto Sans Mono CJK SC</family>
      <family>Noto Sans CJK SC</family>
    </prefer>
  </alias>
</fontconfig>
FONTCFG
fc-cache -f >/dev/null 2>&1 || true

xfconf-query -c xsettings -p /Gdk/WindowScalingFactor -n -t int -s 1
xfconf-query -c xsettings -p /Xft/DPI -n -t int -s 204
xfconf-query -c xsettings -p /Xft/Antialias -n -t int -s 1
xfconf-query -c xsettings -p /Xft/HintStyle -n -t string -s "hintslight"
xfconf-query -c xsettings -p /Xft/RGBA -n -t string -s "none"
xfconf-query -c xsettings -p /Net/ThemeName -n -t string -s "Adwaita-dark"
xfconf-query -c xsettings -p /Gtk/FontName -n -t string -s "Noto Sans CJK SC 9"
xfconf-query -c xsettings -p /Gtk/EnableAccessibility -n -t bool -s true 2>/dev/null || true
gsettings set org.gnome.desktop.interface toolkit-accessibility true 2>/dev/null || true
# Touch-friendly double-tap & drag thresholds for 403 PPI (default 5px is 0.3mm!)
xfconf-query -c xsettings -p /Net/DoubleClickTime -n -t int -s 450
xfconf-query -c xsettings -p /Net/DoubleClickDistance -n -t int -s 36
xfconf-query -c xsettings -p /Net/DndDragThreshold -n -t int -s 20

# Thunar smartphone touch UX: single-tap opens folders/files immediately (long-press = right-click!)
xfconf-query -c thunar -p /misc-single-click -n -t bool -s true 2>/dev/null || true
xfconf-query -c thunar -p /misc-single-click-timeout -n -t uint -s 0 2>/dev/null || true
xfconf-query -c thunar -p /last-icon-view-zoom-level -n -t string -s "THUNAR_ZOOM_LEVEL_100_PERCENT" 2>/dev/null || true

xfconf-query -c xfwm4 -p /general/theme -n -t string -s "Meizu-OLED-Dark"
xfconf-query -c xfwm4 -p /general/title_font -n -t string -s "Noto Sans CJK SC Bold 10"
xfconf-query -c xfwm4 -p /general/button_layout -n -t string -s "|HMC"
xfconf-query -c xfwm4 -p /general/use_compositing -n -t bool -s false
xfconf-query -c xfwm4 -p /general/margin_top -n -t int -s 108
xfconf-query -c xfwm4 -p /general/margin_bottom -n -t int -s 164
xfconf-query -c xfwm4 -p /general/margin_left -n -t int -s 28
xfconf-query -c xfwm4 -p /general/margin_right -n -t int -s 28
xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/power-button-action -n -t uint -s 3 2>/dev/null || true

# 6. Top bar: frameless OLED typography (∷ 应用 | grouped tasklist | spacer | symbolic tray | clock)
pkill xfce4-panel 2>/dev/null || true
sleep 0.5
xfconf-query -c xfce4-panel -p /panels/dark-mode -n -t bool -s true
xfconf-query -c xfce4-panel -p /panels/panel-1/mode -n -t uint -s 0
xfconf-query -c xfce4-panel -p /panels/panel-1/size -n -t int -s 74
xfconf-query -c xfce4-panel -p /panels/panel-1/nrows -n -t int -s 1
xfconf-query -c xfce4-panel -p /panels/panel-1/length -n -t int -s 100
xfconf-query -c xfce4-panel -p /panels/panel-1/length-adjust -n -t bool -s false
xfconf-query -c xfce4-panel -p /panels/panel-1/autohide-behavior -n -t int -s 0
xfconf-query -c xfce4-panel -p /panels/panel-1/position -n -t string -s "p=6;x=0;y=0"
xfconf-query -c xfce4-panel -p /panels/panel-1/position-locked -n -t bool -s true
xfconf-query -c xfce4-panel -p /panels/panel-1/background-style -n -t int -s 0
xfconf-query -c xfce4-panel -p /panels/panel-1/icon-size -n -t int -s 32

xfconf-query -c xfce4-panel -p /plugins/plugin-1/button-title -n -t string -s " 应用"
xfconf-query -c xfce4-panel -p /plugins/plugin-1/show-button-title -n -t bool -s true
xfconf-query -c xfce4-panel -p /plugins/plugin-1/button-icon -n -t string -s "/usr/share/icons/meizu-ink/apps.svg"
xfconf-query -c xfce4-panel -p /plugins/plugin-2/flat-buttons -n -t bool -s false
xfconf-query -c xfce4-panel -p /plugins/plugin-2/show-handle -n -t bool -s false
xfconf-query -c xfce4-panel -p /plugins/plugin-2/grouping -n -t uint -s 1
xfconf-query -c xfce4-panel -p /plugins/plugin-2/show-labels -n -t bool -s false
xfconf-query -c xfce4-panel -p /plugins/plugin-3 -n -t string -s "separator"
xfconf-query -c xfce4-panel -p /plugins/plugin-3/expand -n -t bool -s true
xfconf-query -c xfce4-panel -p /plugins/plugin-3/style -n -t uint -s 0
xfconf-query -c xfce4-panel -p /plugins/plugin-6/symbolic-icons -n -t bool -s true 2>/dev/null || true
xfconf-query -c xfce4-panel -p /plugins/plugin-6/icon-size -n -t int -s 18 2>/dev/null || true
xfconf-query -c xfce4-panel -p /plugins/plugin-8/mode -n -t uint -s 2
xfconf-query -c xfce4-panel -p /plugins/plugin-8/digital-time-format -n -t string -s "%H:%M"
xfconf-query -c xfce4-panel -p /plugins/plugin-8/digital-layout -n -t uint -s 3
xfconf-query -c xfce4-panel -p /plugins/plugin-8/digital-time-font -n -t string -s "Noto Sans CJK SC 11"
xfconf-query -c xfce4-panel -p /panels/panel-1/plugin-ids -n -a \
    -t int -s 1 -t int -s 2 -t int -s 3 -t int -s 6 -t int -s 8

# 7. Bottom Dock: 5 cohesive monochrome icons grouped by a hairline separator
#    [ 终端 · 文件 · 浏览器 ] │ [ 键盘 · 电源 ]
xfconf-query -c xfce4-panel -p /panels/panel-2/mode -n -t uint -s 0
xfconf-query -c xfce4-panel -p /panels/panel-2/size -n -t int -s 134
xfconf-query -c xfce4-panel -p /panels/panel-2/nrows -n -t int -s 1
xfconf-query -c xfce4-panel -p /panels/panel-2/length -n -t int -s 100
xfconf-query -c xfce4-panel -p /panels/panel-2/length-adjust -n -t bool -s false
xfconf-query -c xfce4-panel -p /panels/panel-2/autohide-behavior -n -t int -s 0
xfconf-query -c xfce4-panel -p /panels/panel-2/position -n -t string -s "p=8;x=0;y=0"
xfconf-query -c xfce4-panel -p /panels/panel-2/position-locked -n -t bool -s true
xfconf-query -c xfce4-panel -p /panels/panel-2/background-style -n -t int -s 0
xfconf-query -c xfce4-panel -p /panels/panel-2/icon-size -n -t int -s 48

mkdir -p /root/.config/xfce4/panel/launcher-13 \
         /root/.config/xfce4/panel/launcher-14 \
         /root/.config/xfce4/panel/launcher-15 \
         /root/.config/xfce4/panel/launcher-19 \
         /root/.config/xfce4/panel/launcher-20

cat >/root/.config/xfce4/panel/launcher-13/m1973-terminal.desktop <<'EOF'
[Desktop Entry]
Version=1.0
Type=Application
Name=终端
Exec=xfce4-terminal
Icon=/usr/share/icons/meizu-ink/terminal.svg
Terminal=false
EOF

cat >/root/.config/xfce4/panel/launcher-14/m1973-files.desktop <<'EOF'
[Desktop Entry]
Version=1.0
Type=Application
Name=文件
Exec=thunar
Icon=/usr/share/icons/meizu-ink/files.svg
Terminal=false
EOF

cat >/root/.config/xfce4/panel/launcher-15/m1973-chrome.desktop <<'EOF'
[Desktop Entry]
Version=1.0
Type=Application
Name=浏览器
Exec=/usr/local/bin/chrome %U
Icon=/usr/share/icons/meizu-ink/browser.svg
Terminal=false
EOF

cat >/root/.config/xfce4/panel/launcher-19/m1973-keyboard.desktop <<'EOF'
[Desktop Entry]
Version=1.0
Type=Application
Name=触控键盘
Exec=/usr/local/bin/toggle_osk.sh
Icon=/usr/share/icons/meizu-ink/keyboard.svg
Terminal=false
EOF

cat >/root/.config/xfce4/panel/launcher-20/m1973-power.desktop <<'EOF'
[Desktop Entry]
Version=1.0
Type=Application
Name=电源菜单
Exec=sh -c 'pkill -USR1 -f /usr/local/bin/hw_buttons.py || exec xfce4-session-logout'
Icon=/usr/share/icons/meizu-ink/power.svg
Terminal=false
EOF

xfconf-query -c xfce4-panel -p /plugins/plugin-13 -n -t string -s "launcher"
xfconf-query -c xfce4-panel -p /plugins/plugin-13/items -n -a -t string -s "m1973-terminal.desktop"
xfconf-query -c xfce4-panel -p /plugins/plugin-14 -n -t string -s "launcher"
xfconf-query -c xfce4-panel -p /plugins/plugin-14/items -n -a -t string -s "m1973-files.desktop"
xfconf-query -c xfce4-panel -p /plugins/plugin-15 -n -t string -s "launcher"
xfconf-query -c xfce4-panel -p /plugins/plugin-15/items -n -a -t string -s "m1973-chrome.desktop"
xfconf-query -c xfce4-panel -p /plugins/plugin-19 -n -t string -s "launcher"
xfconf-query -c xfce4-panel -p /plugins/plugin-19/items -n -a -t string -s "m1973-keyboard.desktop"
xfconf-query -c xfce4-panel -p /plugins/plugin-20 -n -t string -s "launcher"
xfconf-query -c xfce4-panel -p /plugins/plugin-20/items -n -a -t string -s "m1973-power.desktop"
xfconf-query -c xfce4-panel -p /plugins/plugin-21 -n -t string -s "separator"
xfconf-query -c xfce4-panel -p /plugins/plugin-21/expand -n -t bool -s true
xfconf-query -c xfce4-panel -p /plugins/plugin-21/style -n -t uint -s 0
xfconf-query -c xfce4-panel -p /plugins/plugin-22 -n -t string -s "separator"
xfconf-query -c xfce4-panel -p /plugins/plugin-22/expand -n -t bool -s true
xfconf-query -c xfce4-panel -p /plugins/plugin-22/style -n -t uint -s 0
xfconf-query -c xfce4-panel -p /plugins/plugin-23 -n -t string -s "separator"
xfconf-query -c xfce4-panel -p /plugins/plugin-23/expand -n -t bool -s false
xfconf-query -c xfce4-panel -p /plugins/plugin-23/style -n -t uint -s 1

# Show browser launcher only when Chromium/Chrome is installed (keeps Lite dock clean)
if [ -x /usr/local/bin/chrome ]; then
    xfconf-query -c xfce4-panel -p /panels/panel-2/plugin-ids -n -a \
        -t int -s 21 -t int -s 13 -t int -s 14 -t int -s 15 -t int -s 23 -t int -s 19 -t int -s 20 -t int -s 22
else
    xfconf-query -c xfce4-panel -p /panels/panel-2/plugin-ids -n -a \
        -t int -s 21 -t int -s 13 -t int -s 14 -t int -s 23 -t int -s 19 -t int -s 20 -t int -s 22
fi

# 8. Wallpaper on every xfdesktop monitor/workspace path & hide desktop clutter
xfconf-query -c xfce4-desktop -p /desktop-icons/style -n -t int -s 0
xfconf-query -c xfce4-desktop -p /backdrop/single-workspace-mode -n -t bool -s true
xfconf-query -c xfce4-desktop -p /backdrop/single-workspace-number -n -t int -s 0
for mon in monitor0 monitorNone-1 monitorNone monitordefault monitorFBDev; do
    xfconf-query -c xfce4-desktop -p "/backdrop/screen0/${mon}/workspace0/last-image" -n -t string -s "$WALLPAPER_PATH"
    xfconf-query -c xfce4-desktop -p "/backdrop/screen0/${mon}/workspace0/image-style" -n -t int -s 5
    xfconf-query -c xfce4-desktop -p "/backdrop/screen0/${mon}/workspace0/color-style" -n -t int -s 0
done
for prop in $(xfconf-query -c xfce4-desktop -l 2>/dev/null | grep -E "last-image|image-path"); do
    xfconf-query -c xfce4-desktop -p "$prop" -s "$WALLPAPER_PATH"
done
for prop in $(xfconf-query -c xfce4-desktop -l 2>/dev/null | grep "image-style"); do
    xfconf-query -c xfce4-desktop -p "$prop" -s 5
done

# 9. Charcoal-ink terminal (#0B0B0C + vermilion cursor + muted mineral palette + truly hidden scrollbar!)
mkdir -p /root/.config/xfce4/terminal
cat >/root/.config/xfce4/terminal/terminalrc <<'TERM'
[Configuration]
ColorForeground=#E6E5E0
ColorBackground=#0B0B0C
ColorCursor=#C84B31
ColorPalette=#1C1C1F;#C85A48;#7FA886;#C9A563;#7B95B2;#A68BB3;#7AA8A6;#CBCAC4;#52524E;#DF7665;#9BC2A1;#DFBE80;#99B2CC;#C0A8CC;#98C2C0;#ECEBE6
FontName=DejaVu Sans Mono 8
BackgroundMode=TERMINAL_BACKGROUND_SOLID
ScrollingBar=TERMINAL_SCROLLBAR_NONE
MiscMenubarDefault=FALSE
MiscBordersDefault=TRUE
TERM
xfconf-query -c xfce4-terminal -p /misc-borders-default -n -t bool -s true 2>/dev/null || true
xfconf-query -c xfce4-terminal -p /misc-menubar-default -n -t bool -s false 2>/dev/null || true
xfconf-query -c xfce4-terminal -p /scrolling-bar -n -t string -s "TERMINAL_SCROLLBAR_NONE" 2>/dev/null || true
xfconf-query -c xfce4-terminal -p /font-name -n -t string -s "DejaVu Sans Mono 8" 2>/dev/null || true
xfconf-query -c xfce4-terminal -p /color-background -n -t string -s "#0B0B0C" 2>/dev/null || true
xfconf-query -c xfce4-terminal -p /color-foreground -n -t string -s "#E6E5E0" 2>/dev/null || true
xfconf-query -c xfce4-terminal -p /color-cursor -n -t string -s "#C84B31" 2>/dev/null || true

# 10. Reload xfdesktop, xfwm4 theme, and xfce4-panel cleanly
pkill xfdesktop 2>/dev/null || true
pkill xfce4-terminal 2>/dev/null || true
sleep 0.8
xfdesktop --display=:0 >/dev/null 2>&1 &
xfce4-panel >/dev/null 2>&1 &
sleep 1.2
xfdesktop --reload >/dev/null 2>&1 || true
xfce4-terminal --show-borders --title="$OS_NAME · $OS_AUTHOR" --geometry=64x24+68+152 -e "sh -c 'fastfetch; echo; echo \"[触控] 单击打开文件 · 长按/双指轻点右键 · 双指滚动\"; echo \"[按键] 短按电源息屏 · 长按电源菜单 · 音量+ & - 唤起键盘\"; echo \"[SSH ] root@172.16.42.1 (密码: linux)\"; exec sh'" >/dev/null 2>&1 &

# Conditional nm-applet: only launch when a real wireless iface (wlan*) exists,
# avoiding the jarring red-X wired icon mistaken for VPN!
if ls /sys/class/net/wl* >/dev/null 2>&1; then
    if command -v nm-applet >/dev/null 2>&1 && ! pgrep -x nm-applet >/dev/null 2>&1; then
        nohup nm-applet >/tmp/nm-applet.log 2>&1 &
    fi
else
    pkill -x nm-applet 2>/dev/null || true
fi

# Only launch blueman-applet if BlueZ actually has an initialized controller
if command -v bluetoothctl >/dev/null 2>&1 && bluetoothctl list 2>/dev/null | grep -q '^Controller '; then
    if command -v blueman-applet >/dev/null 2>&1 && ! pgrep -x blueman-applet >/dev/null 2>&1; then
        nohup blueman-applet >/tmp/blueman-applet.log 2>&1 &
    fi
else
    pkill -x blueman-applet 2>/dev/null || true
    pkill -x blueman-tray 2>/dev/null || true
fi

if [ -x /usr/lib/xfce4/notifyd/xfce4-notifyd ] && ! pgrep -x xfce4-notifyd >/dev/null 2>&1; then
    nohup /usr/lib/xfce4/notifyd/xfce4-notifyd >/tmp/notifyd.log 2>&1 &
fi
echo "RICE_INK_OK"
