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

# 1. Custom system branding & portrait-safe fastfetch config (<=58 cols, zero wrapping!)
mkdir -p /root/.config/fastfetch
cat >/root/.config/fastfetch/config.jsonc <<FFCFG
{
  "\$schema": "https://github.com/fastfetch-cli/fastfetch/raw/dev/doc/json_schema.json",
  "logo": {
    "type": "small",
    "padding": { "top": 1, "left": 1, "right": 2 }
  },
  "display": {
    "separator": "  ",
    "color": {
      "keys": "cyan",
      "title": "bright_green",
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
    { "type": "custom", "key": "触控", "format": "GT9886 十指多点" },
    { "type": "cpu", "key": "芯片" },
    { "type": "memory", "key": "内存" },
    { "type": "locale", "key": "语言" },
    { "type": "custom", "key": "仓库", "format": "HG-ha/meizu-16spro-linux" },
    "break",
    { "type": "colors", "symbol": "circle" }
  ]
}
FFCFG

# 2. Use curated gallery wallpaper (Style 6: 极夜水墨孤峰) if pre-installed; fallback to generator
if [ -s /usr/share/backgrounds/meizu/wallpaper-portrait.png ]; then
    cp -f /usr/share/backgrounds/meizu/wallpaper-portrait.png /root/wallpaper.png
elif [ -s /root/wallpaper.png ]; then
    true
elif [ -x /usr/local/bin/gen_wallpaper.py ] && OS_AUTHOR="$OS_AUTHOR" OS_VERSION="$OS_VERSION" python3 /usr/local/bin/gen_wallpaper.py /root/wallpaper.png; then
    true
else
python3 - <<'PY'
import math, struct, zlib

W, H = 540, 1116

def smoothstep(e0, e1, x):
    t = (x - e0) / (e1 - e0)
    if t <= 0.0:
        return 0.0
    if t >= 1.0:
        return 1.0
    return t * t * (3.0 - 2.0 * t)

stars = {}
s = 19732026
for _ in range(110):
    s = (s * 1664525 + 1013904223) & 0xFFFFFFFF
    sx = 22 + (s % (W - 44))
    s = (s * 1664525 + 1013904223) & 0xFFFFFFFF
    sy = int(H * 0.10) + (s % int(H * 0.78))
    s = (s * 1664525 + 1013904223) & 0xFFFFFFFF
    sb = 0.25 + (s & 255) / 255.0 * 0.65
    stars.setdefault(sy, []).append((sx, sb))

nx_arr = [x / (W - 1) for x in range(W)]
edge_x = [0.72 + 0.28 * smoothstep(0.0, 0.09, min(nx, 1.0 - nx)) for nx in nx_arr]
exp = math.exp
sin = math.sin
cos = math.cos

raw = bytearray()
zero_row = bytes(W * 3)
for y in range(H):
    raw.append(0)
    ny = y / (H - 1)
    if ny < 0.052 or ny > 0.935:
        raw.extend(zero_row)
        continue
    ev = smoothstep(0.052, 0.165, ny) * smoothstep(0.935, 0.815, ny)

    g1 = exp(-((ny - 0.33) / 0.18) ** 2)
    g2 = exp(-((ny - 0.56) / 0.21) ** 2)
    g3 = exp(-((ny - 0.75) / 0.15) ** 2)
    glow_mid = exp(-((ny - 0.45) / 0.30) ** 2)

    c1 = 0.34 + 0.23 * sin(ny * 5.0 - 0.65)
    c2 = 0.65 - 0.20 * cos(ny * 4.3 + 0.45)
    c3 = 0.42 + 0.18 * sin(ny * 6.4 + 1.9)
    shimmer_phase = ny * 26.0

    arc_x = 0.50 + 0.32 * sin((ny - 0.48) * 3.1)
    arc_env = exp(-((ny - 0.48) / 0.26) ** 2)

    row = bytearray(W * 3)
    for x in range(W):
        nx = nx_arr[x]
        ex = ev * edge_x[x]

        d1 = (nx - c1) * 3.6
        d2 = (nx - c2) * 3.1
        d3 = (nx - c3) * 2.5
        w1 = exp(-(d1 * d1))
        w2 = exp(-(d2 * d2))
        w3 = exp(-(d3 * d3))

        dr1 = (nx - c1) * 13.5
        dr2 = (nx - c2) * 10.5
        r1 = exp(-(dr1 * dr1)) * g1
        r2 = exp(-(dr2 * dr2)) * g2

        da = (nx - arc_x) * 36.0
        arc = exp(-(da * da)) * arc_env * 0.45

        wave = 0.88 + 0.12 * sin(shimmer_phase + nx * 11.0)
        a1 = g1 * w1 * wave
        a2 = g2 * w2 * wave
        a3 = g3 * w3

        r = (3.0 + 10.0 * a1 + 58.0 * a2 + 34.0 * a3 + 28.0 * r1 + 72.0 * r2 + 65.0 * arc + 5.0 * glow_mid) * ex
        g = (5.5 + 142.0 * a1 + 38.0 * a2 + 24.0 * a3 + 96.0 * r1 + 36.0 * r2 + 125.0 * arc + 11.0 * glow_mid) * ex
        b = (13.0 + 128.0 * a1 + 158.0 * a2 + 104.0 * a3 + 88.0 * r1 + 110.0 * r2 + 155.0 * arc + 24.0 * glow_mid) * ex

        dith = (((x * 3 + y * 5) & 7) - 3.5) * 0.18
        ri = int(r + dith)
        gi = int(g + dith)
        bi = int(b + dith)
        i = x * 3
        row[i] = 0 if ri < 0 else (255 if ri > 255 else ri)
        row[i + 1] = 0 if gi < 0 else (255 if gi > 255 else gi)
        row[i + 2] = 0 if bi < 0 else (255 if bi > 255 else bi)

    if y in stars:
        for sx, sb in stars[y]:
            val = int(195 * sb * ev)
            i = sx * 3
            row[i] = min(255, row[i] + int(val * 0.78))
            row[i + 1] = min(255, row[i + 1] + int(val * 0.94))
            row[i + 2] = min(255, row[i + 2] + val)
    raw.extend(row)

def ch(tag, data):
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

png = b"\x89PNG\r\n\x1a\n"
png += ch(b"IHDR", struct.pack(">IIBBBBB", W, H, 8, 2, 0, 0, 0))
png += ch(b"IDAT", zlib.compress(bytes(raw), 6))
png += ch(b"IEND", b"")
with open("/root/wallpaper.png", "wb") as f:
    f.write(png)
PY
fi

# 3. Generate custom HiDPI OLED Dark xfwm4 window theme (replaces bright Default-hdpi titlebar!)
python3 - <<'PY'
import math, os

THEME_DIR = "/usr/share/themes/Meizu-OLED-Dark/xfwm4"
os.makedirs(THEME_DIR, exist_ok=True)

with open(os.path.join(THEME_DIR, "themerc"), "w", encoding="utf-8") as f:
    f.write(
        "active_text_color=#F1F5F9\n"
        "inactive_text_color=#64748B\n"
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
        "button_spacing=6\n"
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

H_TITLE = 42
STYLES = {
    "active":   ("#0C1322", "#263854", "#18243A"),
    "inactive": ("#070C16", "#172235", "#101829"),
}

for st, (bg, rim, sep) in STYLES.items():
    pal = [("b", bg), ("r", rim), ("s", sep)]
    # Title bar strips (1x42)
    t_rows = ["r"] + ["b"] * (H_TITLE - 2) + ["s"]
    for i in range(1, 6):
        write_xpm(f"title-{i}-{st}", 1, H_TITLE, pal, t_rows)
    # Top corners (4x42)
    tl_rows = ["rrrr"] + ["rbbb"] * (H_TITLE - 2) + ["rsss"]
    tr_rows = ["rrrr"] + ["bbbr"] * (H_TITLE - 2) + ["sssr"]
    write_xpm(f"top-left-{st}", 4, H_TITLE, pal, tl_rows)
    write_xpm(f"top-right-{st}", 4, H_TITLE, pal, tr_rows)
    # Side & bottom borders (2px subtle obsidian-sapphire frame)
    write_xpm(f"left-{st}", 2, 1, pal, ["rb"])
    write_xpm(f"right-{st}", 2, 1, pal, ["br"])
    write_xpm(f"bottom-{st}", 1, 2, pal, ["b", "r"])
    write_xpm(f"bottom-left-{st}", 4, 4, pal, ["rbbb", "rbbb", "rbbb", "rrrr"])
    write_xpm(f"bottom-right-{st}", 4, 4, pal, ["bbbr", "bbbr", "bbbr", "rrrr"])

# Anti-aliased circular OLED titlebar buttons (36x42 touch-friendly hit targets)
BW, BH = 36, H_TITLE
CX, CY, RAD = (BW - 1) / 2.0, (BH - 1) / 2.0, 8.5

def write_dot_btn(name, bg_hex, rim_hex, sep_hex, dot_hex):
    bg_rgb = hex_to_rgb(bg_hex)
    dot_rgb = hex_to_rgb(dot_hex)
    levels = 8
    syms = "01234567"
    pal = [("r", rim_hex), ("s", sep_hex)]
    for k in range(levels):
        pal.append((syms[k], rgb_to_hex(blend(bg_rgb, dot_rgb, k / (levels - 1)))))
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
            d = math.hypot(x - CX, y - CY)
            cov = max(0.0, min(1.0, RAD + 0.65 - d))
            idx = int(cov * (levels - 1) + 0.5)
            line.append(syms[idx])
        rows.append("".join(line))
    write_xpm(name, BW, BH, pal, rows)

BTN_SPECS = {
    "close":            ("#F87171", "#FCA5A5", "#EF4444", "#334155"),
    "maximize":         ("#34D399", "#6EE7B7", "#10B981", "#334155"),
    "maximize-toggled": ("#22D3EE", "#67E8F9", "#06B6D4", "#334155"),
    "hide":             ("#FBBF24", "#FDE68A", "#F59E0B", "#334155"),
}

bg_a, rim_a, sep_a = STYLES["active"]
bg_i, rim_i, sep_i = STYLES["inactive"]
for btn, (c_act, c_pre, c_prs, c_ina) in BTN_SPECS.items():
    write_dot_btn(f"{btn}-active", bg_a, rim_a, sep_a, c_act)
    write_dot_btn(f"{btn}-prelight", bg_a, rim_a, sep_a, c_pre)
    write_dot_btn(f"{btn}-pressed", bg_a, rim_a, sep_a, c_prs)
    write_dot_btn(f"{btn}-inactive", bg_i, rim_i, sep_i, c_ina)
PY

# 4. Compositor-free OLED CSS: true #000000 panel backing merges into AMOLED rounded bezel
#    while inner pill/squircle buttons render anti-aliased via Cairo with zero square corners!
mkdir -p /root/.config/gtk-3.0
cat >/root/.config/gtk-3.0/gtk.css <<'CSS'
window.xfce4-panel,
.xfce4-panel,
.xfce4-panel.background {
    background-color: #000000;
    background-image: none;
    border: none;
    box-shadow: none;
    color: #F8FAFC;
}

.xfce4-panel button,
.xfce4-panel togglebutton {
    background-color: #10192B;
    background-image: none;
    color: #F1F5F9;
    border: 1px solid #243550;
    border-radius: 18px;
    box-shadow: none;
    margin: 4px 4px;
    padding: 2px 12px;
    text-shadow: none;
    -gtk-icon-shadow: none;
}

/* Remove conflicting blanket override */

.xfce4-panel button:hover,
.xfce4-panel togglebutton:hover {
    background-color: #16233B;
    border-color: #38BDF8;
    color: #FFFFFF;
}

.xfce4-panel button:active,
.xfce4-panel togglebutton:active,
.xfce4-panel button:checked,
.xfce4-panel togglebutton:checked {
    background-color: #0E2B2D;
    border-color: #34D399;
    color: #ECFDF5;
}

/* Crisp readable top-bar labels & clock pill */
.xfce4-panel label,
#applicationmenu-button label,
#clock-button label {
    color: #F8FAFC;
    font-weight: bold;
}

/* Fixed, uncollapsible corner-safe margins on 应用 & clock buttons:
   even with 20+ open windows, neither pill can ever drift into the rounded OLED corners! */
#applicationmenu-button,
#clock-button,
.xfce4-panel .tasklist button {
    min-height: 42px;
    padding: 0 14px;
    margin: 5px 5px;
    border-radius: 16px;
}

#applicationmenu-button {
    background-color: #111C31;
    border: 1px solid #2B3F60;
    margin-left: 88px;
}

#clock-button {
    background-color: #111C31;
    border: 1px solid #2B3F60;
    margin-right: 88px;
}

/* Tasklist pills: dark emerald active highlight, exact centered icon (no hidden label-gap drift!) */
.xfce4-panel .tasklist button {
    background-color: #0D1525;
    border: 1px solid #1E2D45;
    color: #CBD5E1;
    padding: 0 6px;
    min-width: 52px;
}

.xfce4-panel .tasklist button > box {
    padding: 0;
    margin: 0;
}

.xfce4-panel .tasklist button image {
    margin: 0;
    padding: 0;
}

.xfce4-panel .tasklist button:checked,
.xfce4-panel .tasklist button:active {
    background-color: #0E292B;
    border: 1px solid #34D399;
    color: #ECFDF5;
}

/* Bottom dock tactile squircle buttons */
.xfce4-panel .launcher button,
.xfce4-panel .launcher togglebutton,
#showdesktop-button {
    min-width: 58px;
    min-height: 58px;
    padding: 6px;
    margin: 4px 6px;
    background-color: #101A2D;
    border: 1px solid #253652;
    border-radius: 18px;
}

/* Accent Touch Keyboard dock button (plugin-19) */
#launcher-19 button,
#launcher-19 togglebutton {
    background-color: #0C2629;
    border: 1px solid #34D399;
}
#launcher-19 button:hover,
#launcher-19 button:active {
    background-color: #123A3E;
    border-color: #6EE7B7;
}

/* Accent Power Menu dock button (plugin-20) */
#launcher-20 button,
#launcher-20 togglebutton {
    background-color: #2A1219;
    border: 1px solid #F87171;
}
#launcher-20 button:hover,
#launcher-20 button:active {
    background-color: #3F1923;
    border-color: #FCA5A5;
}

/* Comfortable breathing room inside xfce4-terminal */
VteTerminal,
vte-terminal {
    padding: 14px 16px;
}

/* Dark sleek popup menus */
menu,
.menu {
    background-color: #0C1322;
    border: 1px solid #253652;
    color: #F1F5F9;
}
menu menuitem:hover,
.menu menuitem:hover {
    background-color: #15313A;
    color: #ECFDF5;
}
CSS

# 5. Clean HiDPI scaling, PenTile-AMOLED crisp CJK fontconfig & dark OLED WM settings (~403 PPI)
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
xfconf-query -c xsettings -p /Xft/DPI -n -t int -s 144
xfconf-query -c xsettings -p /Xft/Antialias -n -t int -s 1
xfconf-query -c xsettings -p /Xft/HintStyle -n -t string -s "hintslight"
xfconf-query -c xsettings -p /Xft/RGBA -n -t string -s "none"
xfconf-query -c xsettings -p /Net/ThemeName -n -t string -s "Adwaita-dark"
xfconf-query -c xsettings -p /Gtk/FontName -n -t string -s "Noto Sans CJK SC 10"

xfconf-query -c xfwm4 -p /general/theme -n -t string -s "Meizu-OLED-Dark"
xfconf-query -c xfwm4 -p /general/title_font -n -t string -s "Noto Sans CJK SC Bold 10"
xfconf-query -c xfwm4 -p /general/button_layout -n -t string -s "|HMC"
xfconf-query -c xfwm4 -p /general/use_compositing -n -t bool -s false
# Safe-area workspace margins: keeps maximized windows strictly inside the flat inner AMOLED zone
xfconf-query -c xfwm4 -p /general/margin_top -n -t int -s 96
xfconf-query -c xfwm4 -p /general/margin_bottom -n -t int -s 138
xfconf-query -c xfwm4 -p /general/margin_left -n -t int -s 28
xfconf-query -c xfwm4 -p /general/margin_right -n -t int -s 28
xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/power-button-action -n -t uint -s 3 2>/dev/null || true

# 6. Full-width pure OLED black top bezel bar (zero x=0 drift, seamless rounded-corner merge!)
#    Inner padding pushes all pills strictly inside x=104..976, y=24..82.
pkill xfce4-panel 2>/dev/null || true
sleep 0.5
xfconf-query -c xfce4-panel -p /panels/dark-mode -n -t bool -s true
xfconf-query -c xfce4-panel -p /panels/panel-1/mode -n -t uint -s 0
xfconf-query -c xfce4-panel -p /panels/panel-1/size -n -t int -s 62
xfconf-query -c xfce4-panel -p /panels/panel-1/nrows -n -t int -s 1
xfconf-query -c xfce4-panel -p /panels/panel-1/length -n -t int -s 100
xfconf-query -c xfce4-panel -p /panels/panel-1/length-adjust -n -t bool -s false
xfconf-query -c xfce4-panel -p /panels/panel-1/autohide-behavior -n -t int -s 0
xfconf-query -c xfce4-panel -p /panels/panel-1/position -n -t string -s "p=6;x=0;y=0"
xfconf-query -c xfce4-panel -p /panels/panel-1/position-locked -n -t bool -s true
xfconf-query -c xfce4-panel -p /panels/panel-1/background-style -n -t int -s 0
xfconf-query -c xfce4-panel -p /panels/panel-1/icon-size -n -t int -s 26

# Minimal, overflow-proof, corner-safe top bar:
# 应用 (88px left margin) | Grouped Tasklist (1 pill/app) | Expanding Spacer | Tray | 时钟 (88px right margin)
xfconf-query -c xfce4-panel -p /plugins/plugin-1/button-title -n -t string -s "应用"
xfconf-query -c xfce4-panel -p /plugins/plugin-1/show-button-title -n -t bool -s true
xfconf-query -c xfce4-panel -p /plugins/plugin-2/flat-buttons -n -t bool -s false
xfconf-query -c xfce4-panel -p /plugins/plugin-2/show-handle -n -t bool -s false
xfconf-query -c xfce4-panel -p /plugins/plugin-2/grouping -n -t uint -s 1
xfconf-query -c xfce4-panel -p /plugins/plugin-2/show-labels -n -t bool -s false
xfconf-query -c xfce4-panel -p /plugins/plugin-3 -n -t string -s "separator"
xfconf-query -c xfce4-panel -p /plugins/plugin-3/expand -n -t bool -s true
xfconf-query -c xfce4-panel -p /plugins/plugin-3/style -n -t uint -s 0
xfconf-query -c xfce4-panel -p /plugins/plugin-8/mode -n -t uint -s 2
xfconf-query -c xfce4-panel -p /plugins/plugin-8/digital-time-format -n -t string -s "%H:%M"
xfconf-query -c xfce4-panel -p /plugins/plugin-8/digital-layout -n -t uint -s 3
xfconf-query -c xfce4-panel -p /plugins/plugin-8/digital-time-font -n -t string -s "Noto Sans CJK SC Bold 11"
xfconf-query -c xfce4-panel -p /panels/panel-1/plugin-ids -n -a \
    -t int -s 1 -t int -s 2 -t int -s 3 -t int -s 6 -t int -s 8

# 7. ALWAYS-visible full-width pure OLED black bottom dock bezel (y=2122..2232)
#    All 7 dock icons centered strictly inside flat inner OLED zone (clears corners + bottom-left glass chip)
xfconf-query -c xfce4-panel -p /panels/panel-2/mode -n -t uint -s 0
xfconf-query -c xfce4-panel -p /panels/panel-2/size -n -t int -s 110
xfconf-query -c xfce4-panel -p /panels/panel-2/nrows -n -t int -s 1
xfconf-query -c xfce4-panel -p /panels/panel-2/length -n -t int -s 100
xfconf-query -c xfce4-panel -p /panels/panel-2/length-adjust -n -t bool -s false
xfconf-query -c xfce4-panel -p /panels/panel-2/autohide-behavior -n -t int -s 0
xfconf-query -c xfce4-panel -p /panels/panel-2/position -n -t string -s "p=8;x=0;y=0"
xfconf-query -c xfce4-panel -p /panels/panel-2/position-locked -n -t bool -s true
xfconf-query -c xfce4-panel -p /panels/panel-2/background-style -n -t int -s 0
xfconf-query -c xfce4-panel -p /panels/panel-2/icon-size -n -t int -s 36

# Touch Keyboard launcher (plugin-19), Power Menu launcher (plugin-20), Chrome launcher (plugin-15), & centering spacers (21, 22)
mkdir -p /root/.config/xfce4/panel/launcher-15 /root/.config/xfce4/panel/launcher-19 /root/.config/xfce4/panel/launcher-20
cat >/root/.config/xfce4/panel/launcher-15/m1973-chrome.desktop <<'CHR'
[Desktop Entry]
Version=1.0
Type=Application
Name=Chrome 浏览器
Name[zh_CN]=Chrome 浏览器
Name[en]=Chromium
Comment=Chromium Web Browser (Meizu 16s Pro)
Exec=/usr/local/bin/chrome %U
Icon=chromium
Terminal=false
Categories=Network;WebBrowser;
CHR

cat >/root/.config/xfce4/panel/launcher-19/m1973-keyboard.desktop <<'KBD'
[Desktop Entry]
Version=1.0
Type=Application
Name=触控键盘
Name[zh_CN]=触控键盘
Name[en]=Keyboard
Comment=唤起或隐藏 Onboard 触控键盘
Exec=/usr/local/bin/toggle_osk.sh
Icon=input-keyboard
Terminal=false
Categories=Utility;
KBD

cat >/root/.config/xfce4/panel/launcher-20/m1973-power.desktop <<'PWR'
[Desktop Entry]
Version=1.0
Type=Application
Name=电源菜单
Name[zh_CN]=电源菜单
Name[en]=Power
Comment=息屏、重启与关机菜单
Exec=sh -c 'pkill -USR1 -f /usr/local/bin/hw_buttons.py || exec xfce4-session-logout'
Icon=xfsm-shutdown
Terminal=false
Categories=System;
PWR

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

xfconf-query -c xfce4-panel -p /panels/panel-2/plugin-ids -n -a \
    -t int -s 21 -t int -s 11 -t int -s 13 -t int -s 14 -t int -s 15 -t int -s 16 -t int -s 19 -t int -s 20 -t int -s 22

# 8. Force OLED Aurora wallpaper on every xfdesktop monitor/workspace path & hide desktop clutter
xfconf-query -c xfce4-desktop -p /desktop-icons/style -n -t int -s 0
xfconf-query -c xfce4-desktop -p /backdrop/single-workspace-mode -n -t bool -s true
xfconf-query -c xfce4-desktop -p /backdrop/single-workspace-number -n -t int -s 0
for mon in monitor0 monitorNone-1 monitorNone monitordefault monitorFBDev; do
    xfconf-query -c xfce4-desktop -p "/backdrop/screen0/${mon}/workspace0/last-image" -n -t string -s /root/wallpaper.png
    xfconf-query -c xfce4-desktop -p "/backdrop/screen0/${mon}/workspace0/image-style" -n -t int -s 5
    xfconf-query -c xfce4-desktop -p "/backdrop/screen0/${mon}/workspace0/color-style" -n -t int -s 0
done
for prop in $(xfconf-query -c xfce4-desktop -l 2>/dev/null | grep -E "last-image|image-path"); do
    xfconf-query -c xfce4-desktop -p "$prop" -s /root/wallpaper.png
done
for prop in $(xfconf-query -c xfce4-desktop -l 2>/dev/null | grep "image-style"); do
    xfconf-query -c xfce4-desktop -p "$prop" -s 5
done

# 9. Deep OLED Obsidian xfce4-terminal config (both terminalrc & xfconf channel!)
mkdir -p /root/.config/xfce4/terminal
cat >/root/.config/xfce4/terminal/terminalrc <<'TERM'
[Configuration]
ColorForeground=#E2E8F0
ColorBackground=#070B14
ColorCursor=#34D399
ColorPalette=#0F172A;#F87171;#34D399;#FBBF24;#60A5FA;#C084FC;#22D3EE;#CBD5E1;#475569;#FCA5A5;#6EE7B7;#FDE68A;#93C5FD;#D8B4FE;#67E8F9;#F8FAFC
FontName=DejaVu Sans Mono 9
BackgroundMode=TERMINAL_BACKGROUND_SOLID
ScrollingBar=TERMINAL_SCROLLBAR_NONE
MiscMenubarDefault=FALSE
MiscBordersDefault=TRUE
TERM
xfconf-query -c xfce4-terminal -p /misc-borders-default -n -t bool -s true 2>/dev/null || true
xfconf-query -c xfce4-terminal -p /misc-menubar-default -n -t bool -s false 2>/dev/null || true
xfconf-query -c xfce4-terminal -p /font-name -n -t string -s "DejaVu Sans Mono 9" 2>/dev/null || true
xfconf-query -c xfce4-terminal -p /color-background -n -t string -s "#070B14" 2>/dev/null || true

# 10. Reload xfdesktop, xfwm4 theme, and xfce4-panel cleanly
pkill xfdesktop 2>/dev/null || true
pkill xfce4-terminal 2>/dev/null || true
sleep 0.8
xfdesktop --display=:0 >/dev/null 2>&1 &
xfce4-panel >/dev/null 2>&1 &
sleep 1.2
xfdesktop --reload >/dev/null 2>&1 || true
xfce4-terminal --show-borders --title="$OS_NAME · $OS_AUTHOR" --geometry=74x30+112+160 -e "sh -c 'fastfetch; echo; echo \"[OK] 触控键盘: 点击底部 Dock 键盘图标 或 音量+ & 音量-\"; echo \"[OK] 实体按键: 短按电源开菜单 / 音量键调音量 HUD\"; echo \"[OK] 远程登录: ssh root@172.16.42.1 (密码: linux)\"; exec sh'" >/dev/null 2>&1 &

# Launch tray applets (Wi-Fi / Bluetooth / Notifications) if installed
if command -v nm-applet >/dev/null 2>&1 && ! pgrep -x nm-applet >/dev/null 2>&1; then
    nohup nm-applet >/tmp/nm-applet.log 2>&1 &
fi
if command -v blueman-applet >/dev/null 2>&1 && ! pgrep -x blueman-applet >/dev/null 2>&1; then
    nohup blueman-applet >/tmp/blueman-applet.log 2>&1 &
fi
if [ -x /usr/lib/xfce4/notifyd/xfce4-notifyd ] && ! pgrep -x xfce4-notifyd >/dev/null 2>&1; then
    nohup /usr/lib/xfce4/notifyd/xfce4-notifyd >/tmp/notifyd.log 2>&1 &
fi
echo "RICE_AURORA_OK"
