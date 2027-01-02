#!/bin/sh
set -e
export DISPLAY=:0
export HOME=/root
export XDG_RUNTIME_DIR=/tmp/runtime-root
export LANG="${LANG:-zh_CN.UTF-8}"
export LC_ALL="${LC_ALL:-zh_CN.UTF-8}"
export LANGUAGE="${LANGUAGE:-zh_CN:zh}"
export MUSL_LOCPATH="${MUSL_LOCPATH:-/usr/share/i18n/locales/musl}"
mkdir -p "$XDG_RUNTIME_DIR"
chmod 700 "$XDG_RUNTIME_DIR"
cd /root 2>/dev/null || true

OS_AUTHOR="${OS_AUTHOR:-HG-ha}"
OS_NAME="${OS_NAME:-Meizu 16s Pro Linux}"
OS_VERSION="${OS_VERSION:-7.4-m1973.1}"
OS_REPO="${OS_REPO:-https://github.com/HG-ha/meizu-16spro-linux}"
OS_HOST="${OS_HOST:-meizu-16spro}"

CUR_HOST=$(hostname 2>/dev/null || true)
if [ -z "$CUR_HOST" ] || [ "$CUR_HOST" = "(none)" ] || [ "$CUR_HOST" = "localhost" ]; then
    hostname "$OS_HOST" 2>/dev/null || true
fi

MODE="${1:-all}"
XPID=$(pidof xfce4-session 2>/dev/null | awk '{print $1}')
if [ -n "$XPID" ] && [ -r "/proc/$XPID/environ" ]; then
    BUS=$(tr '\0' '\n' < "/proc/$XPID/environ" | grep '^DBUS_SESSION_BUS_ADDRESS=' | head -n1 | cut -d= -f2-)
    [ -n "$BUS" ] && export DBUS_SESSION_BUS_ADDRESS="$BUS"
fi

set_xfconf_int() {
    local ch="$1" prop="$2" val="$3"
    xfconf-query -c "$ch" -p "$prop" -s "$val" -n -t int 2>/dev/null || \
        xfconf-query -c "$ch" -p "$prop" -s "$val" -t uint 2>/dev/null || true
}

set_xfconf_uint() {
    local ch="$1" prop="$2" val="$3"
    xfconf-query -c "$ch" -p "$prop" -s "$val" -n -t uint 2>/dev/null || \
        xfconf-query -c "$ch" -p "$prop" -s "$val" -t int 2>/dev/null || true
}

show_welcome_once() {
    local marker_local="/root/.m1973_welcomed"
    [ -e "$marker_local" ] && return 0

    local show=1
    if [ -b /dev/sda14 ]; then
        local mnt="/tmp/.m1973_cw"
        mkdir -p "$mnt"
        if mount -t ext4 -o ro /dev/sda14 "$mnt" 2>/dev/null; then
            if [ -f "$mnt/meizu-linux/rootfs.sqfs" ]; then
                if [ -f "$mnt/meizu-linux/.welcomed" ]; then
                    show=0
                elif mount -o remount,rw "$mnt" 2>/dev/null; then
                    : > "$mnt/meizu-linux/.welcomed" 2>/dev/null || true
                    sync 2>/dev/null || true
                    mount -o remount,ro "$mnt" 2>/dev/null || true
                fi
            fi
            umount "$mnt" 2>/dev/null || true
        fi
        rmdir "$mnt" 2>/dev/null || true
    fi

    : > "$marker_local" 2>/dev/null || true
    if [ "$show" = "1" ] && ! pgrep -x xfce4-terminal >/dev/null 2>&1; then
        sleep 0.2
        xfce4-terminal --working-directory=/root --default-working-directory=/root --geometry=60x21+72+120 --show-borders --title="$OS_NAME · $OS_AUTHOR" -e "${SHELL_BIN:-/bin/bash} -c 'cd /root; fastfetch; echo; echo \"[触控] 单击打开 · 长按右键 · 双指滚动 / 捏合缩放字号\"; echo \"[按键] 短按息屏 · 长按电源菜单 · 音量±唤起键盘\"; echo \"[帮助] 输入 m1973-help 查看速查 · SSH 172.16.42.1\"; exec ${SHELL_BIN:-/bin/bash} -i'" >/dev/null 2>&1 &
    fi
}

if [ "$MODE" = "--post" ]; then
    # Post-session launcher only (panel/wm/desktop already started with preseeded XML!)
    # Brief settle so xfsettingsd publishes Xft.dpi: 256 before any first-boot welcome window opens.
    for _ in $(seq 1 30); do
        if command -v xrdb >/dev/null 2>&1; then
            xrdb -query 2>/dev/null | grep -qi 'Xft\.dpi:[[:space:]]*256' && break
        else
            pgrep -x xfsettingsd >/dev/null 2>&1 && break
        fi
        sleep 0.2
    done
    # Only pop the welcome/cheat-sheet terminal once on first boot; clean wallpaper desktop thereafter.
    show_welcome_once
    # Unified OLED Wi-Fi & BT status icons are rendered natively by hw_buttons.py
    pkill -x nm-applet 2>/dev/null || true
    pkill -x blueman-applet 2>/dev/null || true
    pkill -x blueman-tray 2>/dev/null || true
    # Apply phone-first Mousepad / FileRoller / libadwaita GSettings while session DBus is alive
    if command -v gsettings >/dev/null 2>&1; then
        gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark' 2>/dev/null || true
        gsettings set org.gnome.desktop.interface document-font-name 'Noto Sans CJK SC 10' 2>/dev/null || true
        gsettings set org.gnome.desktop.interface monospace-font-name 'DejaVu Sans Mono 9' 2>/dev/null || true
        gsettings set org.gnome.FileRoller.UI window-width 980 2>/dev/null || true
        gsettings set org.gnome.FileRoller.UI window-height 1240 2>/dev/null || true
        gsettings set org.xfce.mousepad.preferences.window menubar-visible false 2>/dev/null || true
        gsettings set org.xfce.mousepad.preferences.window toolbar-visible true 2>/dev/null || true
        gsettings set org.xfce.mousepad.preferences.window toolbar-icon-size 'large-toolbar' 2>/dev/null || true
        gsettings set org.xfce.mousepad.preferences.window toolbar-style 'icons' 2>/dev/null || true
        gsettings set org.xfce.mousepad.preferences.window client-side-decorations false 2>/dev/null || true
        gsettings set org.xfce.mousepad.preferences.view show-line-numbers true 2>/dev/null || true
        gsettings set org.xfce.mousepad.preferences.view word-wrap true 2>/dev/null || true
        gsettings set org.xfce.mousepad.preferences.view font-name 'DejaVu Sans Mono 9' 2>/dev/null || true
        gsettings set org.xfce.mousepad.preferences.view color-scheme 'oblivion' 2>/dev/null || true
        gsettings set org.xfce.mousepad.state.window width uint32 1000 2>/dev/null || true
        gsettings set org.xfce.mousepad.state.window height uint32 1280 2>/dev/null || true
        gsettings set org.xfce.mousepad.preferences.window remember-size true 2>/dev/null || true
    fi
    if [ -x /usr/lib/xfce4/notifyd/xfce4-notifyd ] && ! pgrep -x xfce4-notifyd >/dev/null 2>&1; then
        nohup /usr/lib/xfce4/notifyd/xfce4-notifyd >/tmp/notifyd.log 2>&1 &
    fi
    echo "RICE_POST_OK"
    exit 0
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
      "width": 6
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
    { "type": "custom", "key": "屏幕", "format": "1080×2232 AMOLED (403 PPI)" },
    { "type": "custom", "key": "触控", "format": "GT9886 十指多点 + 捏合缩放" },
    { "type": "cpu", "key": "芯片" },
    { "type": "memory", "key": "内存" },
    { "type": "locale", "key": "语言" },
    { "type": "custom", "key": "仓库", "format": "HG-ha/meizu-16spro-linux" }
  ]
}
FFCFG

# 1.5. Calm Flyme-minimal two-line prompt (clean breathing room, Meizu sky-slate accent, no Kali skull/brackets!)
if [ -x /bin/bash ]; then
    sed -i 's|^root:\([^:]*:[^:]*:[^:]*:[^:]*:[^:]*\):/bin/sh$|root:\1:/bin/bash|' /etc/passwd 2>/dev/null || true
    SHELL_BIN="/bin/bash"
else
    SHELL_BIN="/bin/sh"
fi

cat >/root/.bashrc <<'BASHRC'
# Meizu 16s Pro Linux · Flyme Minimal Prompt (clean, airy, zero clutter)
export LANG="${LANG:-zh_CN.UTF-8}"
export LC_ALL="${LC_ALL:-zh_CN.UTF-8}"
export LANGUAGE="${LANGUAGE:-zh_CN:zh}"
export MUSL_LOCPATH="${MUSL_LOCPATH:-/usr/share/i18n/locales/musl}"
export TERM="${TERM:-xterm-256color}"

# Useful colors & aliases
alias ls='ls --color=auto'
alias ll='ls -lh --color=auto'
alias la='ls -lha --color=auto'
alias grep='grep --color=auto'
alias sysinfo='fastfetch'

# History comfort
HISTSIZE=2000
HISTFILESIZE=4000
HISTCONTROL=ignoredups:erasedups
shopt -s histappend checkwinsize 2>/dev/null || true

__m1973_prompt() {
    local rc=$?
    local c_mute='\[\e[38;5;244m\]'
    local c_flyme='\[\e[38;5;74m\]'
    local c_path='\[\e[1;38;5;254m\]'
    local c_err='\[\e[1;38;5;167m\]'
    local c_rst='\[\e[0m\]'
    local arrow="${c_flyme}›${c_rst}"
    local status_tag=''
    if [ "$rc" -ne 0 ]; then
        arrow="${c_err}›${c_rst}"
        status_tag=" ${c_err}${rc}${c_rst}"
    fi
    PS1="${c_path}\w${c_rst}${status_tag} ${arrow} "
}
PROMPT_COMMAND=__m1973_prompt
BASHRC

# Keep POSIX /etc/profile.d fallback clean for non-bash login shells (e.g. BusyBox ash)
mkdir -p /etc/profile.d
cat >/etc/profile.d/m1973_prompt.sh <<'SHRC'
export LANG="${LANG:-zh_CN.UTF-8}"
export LC_ALL="${LC_ALL:-zh_CN.UTF-8}"
export LANGUAGE="${LANGUAGE:-zh_CN:zh}"
export MUSL_LOCPATH="${MUSL_LOCPATH:-/usr/share/i18n/locales/musl}"
export GSK_RENDERER=cairo
export LIBGL_ALWAYS_SOFTWARE=1
if [ -n "${BASH_VERSION:-}" ]; then
    [ -r /root/.bashrc ] && . /root/.bashrc
else
    PS1='\[\e[1;38;5;254m\]\w\[\e[0m\] \[\e[38;5;74m\]›\[\e[0m\] '
fi
SHRC

# Friendly `bash` login default for new xfce4-terminal tabs/windows
cat >/usr/local/bin/m1973-help <<'HLP'
#!/bin/sh
cat <<'TXT'
Meizu 16s Pro Linux · 常用命令速查
  sysinfo              查看系统信息 (fastfetch)
  ls / ll / la         列出目录 / 详情 / 含隐藏文件
  apk add <pkg>        安装软件包 (Alpine 软件源)
  df -h / free -h      查看存储 / 内存占用
  ip a                 查看网络接口 (USB: 172.16.42.1)
  toggle_osk.sh        呼出 / 收起触控键盘
  help <内建命令>       查看 Bash 内建命令详细说明 (例如 help cd)
  man / <cmd> --help   查看外部命令帮助
TXT
HLP
chmod +x /usr/local/bin/m1973-help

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
  <rect x="5.5" y="5.5" width="8" height="8" rx="2"/>
  <rect x="18.5" y="5.5" width="8" height="8" rx="2"/>
  <rect x="5.5" y="18.5" width="8" height="8" rx="2"/>
  <rect x="18.5" y="18.5" width="8" height="8" rx="2" fill="{MUTED}"/>
</svg>''',

    "terminal.svg": f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" fill="none" stroke="{FG}" stroke-width="2.15" stroke-linecap="round" stroke-linejoin="round">
  <rect x="3.5" y="5.5" width="25" height="21" rx="4.2"/>
  <polyline points="9.5,12.2 14,16 9.5,19.8"/>
  <line x1="16.5" y1="19.8" x2="22.5" y2="19.8"/>
</svg>''',

    "files.svg": f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" fill="none" stroke="{FG}" stroke-width="2.15" stroke-linecap="round" stroke-linejoin="round">
  <path d="M3.8 9.8A2.8 2.8 0 0 1 6.6 7h5.4l2.5 2.8H25.4a2.8 2.8 0 0 1 2.8 2.8v10.6a2.8 2.8 0 0 1-2.8 2.8H6.6a2.8 2.8 0 0 1-2.8-2.8z"/>
</svg>''',

    "browser.svg": f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" fill="none" stroke="{FG}" stroke-width="2.15" stroke-linecap="round" stroke-linejoin="round">
  <circle cx="16" cy="16" r="11.5"/>
  <ellipse cx="16" cy="16" rx="5.0" ry="11.5"/>
  <line x1="5.0" y1="16" x2="27.0" y2="16"/>
</svg>''',

    "keyboard.svg": f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" fill="none" stroke="{FG}" stroke-width="2.15" stroke-linecap="round" stroke-linejoin="round">
  <rect x="3.2" y="7.2" width="25.6" height="17.6" rx="3.8"/>
  <line x1="8.2" y1="12.6" x2="9.8" y2="12.6"/>
  <line x1="13.2" y1="12.6" x2="14.8" y2="12.6"/>
  <line x1="18.2" y1="12.6" x2="19.8" y2="12.6"/>
  <line x1="22.8" y1="12.6" x2="24.2" y2="12.6"/>
  <line x1="10.0" y1="19.8" x2="22.0" y2="19.8"/>
</svg>''',

    "power.svg": f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" fill="none" stroke-width="2.25" stroke-linecap="round">
  <path d="M9.8 8.6A10.2 10.2 0 1 0 22.2 8.6" stroke="{FG}"/>
  <line x1="16" y1="4.8" x2="16" y2="15.2" stroke="{ACCENT}"/>
</svg>''',

    "wifi.svg": f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" fill="none" stroke="{FG}" stroke-width="2.15" stroke-linecap="round">
  <path d="M4.2 11.8a16.8 16.8 0 0 1 23.6 0"/>
  <path d="M8.5 16.4a10.6 10.6 0 0 1 15 0"/>
  <path d="M12.8 21a4.6 4.6 0 0 1 6.4 0"/>
  <circle cx="16" cy="25" r="1.7" fill="{FG}" stroke="none"/>
</svg>''',

    "bluetooth.svg": f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" fill="none" stroke="{FG}" stroke-width="2.15" stroke-linecap="round" stroke-linejoin="round">
  <polyline points="10.2,11.2 21.8,20.8 16,26.2 16,5.8 21.8,11.2 10.2,20.8"/>
</svg>''',

    "display.svg": f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" fill="none" stroke="{FG}" stroke-width="2.15" stroke-linecap="round" stroke-linejoin="round">
  <rect x="8.5" y="4.2" width="15" height="23.6" rx="3.5"/>
  <line x1="14" y1="23.6" x2="18" y2="23.6"/>
</svg>''',

    "sound.svg": f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" fill="none" stroke="{FG}" stroke-width="2.15" stroke-linecap="round" stroke-linejoin="round">
  <polygon points="5.5,12.5 10.5,12.5 16.5,7.2 16.5,24.8 10.5,19.5 5.5,19.5"/>
  <path d="M20.5 12.2a5.2 5.2 0 0 1 0 7.6"/>
  <path d="M24.2 8.8a10 10 0 0 1 0 14.4"/>
</svg>''',

    "about.svg": f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" fill="none" stroke="{FG}" stroke-width="2.15" stroke-linecap="round">
  <circle cx="16" cy="16" r="11.5"/>
  <line x1="16" y1="14.5" x2="16" y2="22"/>
  <circle cx="16" cy="10.2" r="1.3" fill="{FG}" stroke="none"/>
</svg>''',

    "settings.svg": f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" fill="none" stroke="{FG}" stroke-width="2.05" stroke-linecap="round" stroke-linejoin="round">
  <circle cx="16" cy="16" r="4.2"/>
  <path d="M16 4.8v2.6M16 24.6v2.6M4.8 16h2.6M24.6 16h2.6M8.1 8.1l1.8 1.8M22.1 22.1l1.8 1.8M23.9 8.1l-1.8 1.8M9.9 22.1l-1.8 1.8"/>
</svg>''',

    "text.svg": f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" fill="none" stroke="{FG}" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round">
  <rect x="6.2" y="4.2" width="19.6" height="23.6" rx="3.4"/>
  <line x1="10.8" y1="11.2" x2="21.2" y2="11.2"/>
  <line x1="10.8" y1="16" x2="21.2" y2="16"/>
  <line x1="10.8" y1="20.8" x2="17.2" y2="20.8"/>
</svg>''',

    "image.svg": f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" fill="none" stroke="{FG}" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round">
  <rect x="4.2" y="6.2" width="23.6" height="19.6" rx="3.4"/>
  <circle cx="11.2" cy="12.6" r="2.2"/>
  <polyline points="6.2,23.2 13.4,16.2 18.8,20.8 22.4,17.4 26.8,22.2"/>
</svg>''',

    "archive.svg": f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" fill="none" stroke="{FG}" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round">
  <rect x="4.5" y="6" width="23" height="5.5" rx="2"/>
  <path d="M6.8 11.5h18.4v12a2.8 2.8 0 0 1-2.8 2.8H9.6a2.8 2.8 0 0 1-2.8-2.8z"/>
  <line x1="13" y1="16.8" x2="19" y2="16.8"/>
</svg>''',

    "screenshot.svg": f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" fill="none" stroke="{FG}" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round">
  <path d="M5 11.5V7.8A2.8 2.8 0 0 1 7.8 5h3.7M20.5 5h3.7A2.8 2.8 0 0 1 27 7.8v3.7M27 20.5v3.7a2.8 2.8 0 0 1-2.8 2.8h-3.7M11.5 27H7.8A2.8 2.8 0 0 1 5 24.2v-3.7"/>
  <circle cx="16" cy="16" r="4.2"/>
</svg>''',

    "task.svg": f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" fill="none" stroke="{FG}" stroke-width="2.15" stroke-linecap="round" stroke-linejoin="round">
  <rect x="4.2" y="5.5" width="23.6" height="21" rx="3.8"/>
  <polyline points="8.2,17.2 12.4,17.2 14.8,11.6 17.6,20.8 20.2,15.6 23.8,15.6"/>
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
        "button_offset=12\n"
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

H_TITLE = 72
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

BW, BH = 68, H_TITLE
CX, CY = (BW - 1) / 2.0, (BH - 1) / 2.0

def seg_dist(px, py, x1, y1, x2, y2):
    dx, dy = x2 - x1, y2 - y1
    l2 = dx * dx + dy * dy
    if l2 == 0.0:
        return math.hypot(px - x1, py - y1)
    t = max(0.0, min(1.0, ((px - x1) * dx + (py - y1) * dy) / l2))
    return math.hypot(px - (x1 + t * dx), py - (y1 + t * dy))

def glyph_dist(kind, x, y):
    r = 10.0
    if kind == "hide":
        return seg_dist(x, y, CX - r, CY + 1.5, CX + r, CY + 1.5)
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
            cov = max(0.0, min(1.0, 1.15 + 0.65 - d))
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

# 3.5. System-wide "玄墨 · 石墨" GTK3 + GTK2 Dark Theme (/usr/share/themes/Meizu-OLED-Dark)
#      Fixes white fallback when Adwaita-dark is absent on Alpine, unifying Thunar, AppFinder,
#      Settings, Dialogs, Menus, Entries, and Selections into our exact OLED/Graphite/Vermilion palette!
mkdir -p /usr/share/themes/Meizu-OLED-Dark/gtk-3.0 /usr/share/themes/Meizu-OLED-Dark/gtk-2.0
cat >/usr/share/themes/Meizu-OLED-Dark/index.theme <<'IDX'
[Desktop Entry]
Type=X-GNOME-Metatheme
Name=Meizu-OLED-Dark
Comment=Meizu 16s Pro OLED Graphite Dark Theme

[X-GNOME-Metatheme]
GtkTheme=Meizu-OLED-Dark
MetacityTheme=Meizu-OLED-Dark
IconTheme=ubuntu-mono-dark
IDX

cat >/usr/share/themes/Meizu-OLED-Dark/gtk-3.0/gtk.css <<'THEMECSS'
@import url("resource:///org/gtk/libgtk/theme/Adwaita/gtk-dark.css");

@define-color theme_fg_color #ECEBE6;
@define-color theme_text_color #ECEBE6;
@define-color theme_bg_color #0E0E11;
@define-color theme_base_color #0A0A0C;
@define-color theme_selected_bg_color #C84B31;
@define-color theme_selected_fg_color #FFFFFF;
@define-color insensitive_bg_color #0C0C0E;
@define-color insensitive_fg_color #6E6D68;
@define-color insensitive_base_color #09090B;
@define-color theme_unfocused_fg_color #A6A5A0;
@define-color theme_unfocused_text_color #ECEBE6;
@define-color theme_unfocused_bg_color #0C0C0F;
@define-color theme_unfocused_base_color #09090B;
@define-color theme_unfocused_selected_bg_color #8F3826;
@define-color theme_unfocused_selected_fg_color #ECEBE6;
@define-color borders #232329;
@define-color unfocused_borders #1B1B20;
@define-color content_view_bg #0A0A0C;
@define-color text_view_bg #0A0A0C;

window,
dialog,
messagedialog,
.background {
    background-color: #0E0E11;
    color: #ECEBE6;
}

headerbar,
.titlebar,
toolbar,
.primary-toolbar,
actionbar,
statusbar {
    background-color: #121216;
    background-image: none;
    border-color: #232329;
    color: #ECEBE6;
    box-shadow: none;
}

treeview.view,
iconview,
.view,
textview,
textview text,
list,
listbox,
flowbox {
    background-color: #0A0A0C;
    color: #ECEBE6;
}

treeview.view header button {
    background-color: #111115;
    background-image: none;
    border-color: #222228;
    color: #A6A5A0;
}

treeview.view:selected,
treeview.view:selected:focus,
iconview:selected,
iconview:selected:focus,
.view:selected,
.view:selected:focus,
row:selected,
flowboxchild:selected,
label selection,
entry selection,
textview text selection {
    background-color: #C84B31;
    color: #FFFFFF;
}

placessidebar,
.sidebar,
scrolledwindow.sidebar,
.sidebar list,
.sidebar treeview.view {
    background-color: #0F0F13;
    color: #D8D7D2;
    border-color: #222228;
}

placessidebar row:selected,
.sidebar row:selected {
    background-color: #1C1C22;
    color: #FFFFFF;
    box-shadow: inset 3px 0 0 #C84B31;
}

button {
    background-color: #17171C;
    background-image: none;
    border: 1px solid #282830;
    border-radius: 12px;
    color: #ECEBE6;
    box-shadow: none;
    text-shadow: none;
}

button:hover {
    background-color: #212128;
    border-color: #383842;
    color: #FFFFFF;
}

button:active,
button:checked {
    background-color: #282830;
    border-color: #C84B31;
    color: #FFFFFF;
}

button.suggested-action {
    background-color: #C84B31;
    background-image: none;
    border-color: #D95B40;
    color: #FFFFFF;
}

button.destructive-action {
    background-color: #8C2820;
    background-image: none;
    border-color: #B0352B;
    color: #FFFFFF;
}

button.flat,
toolbar button,
.path-bar button {
    background-color: transparent;
    border-color: transparent;
}

toolbar button:hover,
.path-bar button:hover,
.path-bar button:checked {
    background-color: #1E1E24;
    border-color: #2E2E38;
}

entry,
spinbutton,
combobox button.combo {
    background-color: #121216;
    background-image: none;
    border: 1px solid #282830;
    border-radius: 12px;
    color: #ECEBE6;
    caret-color: #C84B31;
    box-shadow: none;
}

entry:focus,
spinbutton:focus {
    border-color: #C84B31;
    box-shadow: inset 0 0 0 1px #C84B31;
}

popover,
popover.background,
menu,
.menu,
.context-menu,
tooltip,
tooltip.background {
    background-color: #121216;
    background-image: none;
    border: 1px solid #282830;
    color: #ECEBE6;
}

menu menuitem:hover,
.menu menuitem:hover,
modelbutton:hover {
    background-color: #22222A;
    color: #FFFFFF;
}

switch {
    background-color: #1C1C22;
    border-color: #2E2E38;
}

switch:checked {
    background-color: #C84B31;
    border-color: #C84B31;
}

checkbutton check:checked,
radiobutton radio:checked {
    background-color: #C84B31;
    background-image: none;
    border-color: #C84B31;
    color: #FFFFFF;
}

progressbar trough,
scale trough {
    background-color: #1E1E24;
    border-color: #282830;
}

progressbar progress,
scale highlight {
    background-color: #C84B31;
    background-image: none;
    border-color: #C84B31;
}

notebook > header {
    background-color: #0C0C0F;
    border-color: #222228;
}

notebook > header > tabs > tab:checked {
    background-color: #15151A;
    box-shadow: inset 0 -3px 0 #C84B31;
    color: #FFFFFF;
}

scrollbar,
scrollbar trough {
    background-color: #0B0B0D;
    border: none;
}

scrollbar slider {
    background-color: #2C2C34;
    min-width: 12px;
    min-height: 52px;
    border-radius: 6px;
}

scrollbar slider:hover,
scrollbar slider:active {
    background-color: #C84B31;
}

separator {
    background-color: #202026;
}

/* Restrained OLED infobar (no glaring pink root-warning banners) */
infobar,
infobar > revealer > box,
infobar.warning,
infobar.warning > revealer > box,
infobar.error,
infobar.error > revealer > box {
    background-color: #171313;
    background-image: none;
    border-bottom: 1px solid #302220;
    color: #C8C2BE;
    padding: 4px 12px;
    box-shadow: none;
}
infobar label {
    color: #C8C2BE;
    font-size: 19px;
}

/* Phone-first touch toolbar & headerbar icon scaling across Thunar, TaskMgr, Mousepad, Ristretto */
toolbar button image,
.primary-toolbar button image,
headerbar button image,
.path-bar button image {
    -gtk-icon-transform: scale(1.45);
    min-width: 28px;
    min-height: 28px;
}
.sidebar row {
    min-height: 52px;
    padding: 6px 12px;
}
treeview.view row,
treeview.view cell {
    padding-top: 8px;
    padding-bottom: 8px;
}
THEMECSS

cat >/usr/share/themes/Meizu-OLED-Dark/gtk-2.0/gtkrc <<'GTK2RC'
gtk-color-scheme = "base_color:#0A0A0C\nbg_color:#0E0E11\ntooltip_bg_color:#121216\nselected_bg_color:#C84B31\ntext_color:#ECEBE6\nfg_color:#ECEBE6\ntooltip_fg_color:#ECEBE6\nselected_fg_color:#FFFFFF\nlink_color:#DF7665"

style "meizu-dark" {
    fg[NORMAL]        = "#ECEBE6"
    fg[PRELIGHT]      = "#FFFFFF"
    fg[ACTIVE]        = "#FFFFFF"
    fg[SELECTED]      = "#FFFFFF"
    fg[INSENSITIVE]   = "#6E6D68"

    bg[NORMAL]        = "#0E0E11"
    bg[PRELIGHT]      = "#1B1B21"
    bg[ACTIVE]        = "#22222A"
    bg[SELECTED]      = "#C84B31"
    bg[INSENSITIVE]   = "#0C0C0E"

    base[NORMAL]      = "#0A0A0C"
    base[PRELIGHT]    = "#141419"
    base[ACTIVE]      = "#8F3826"
    base[SELECTED]    = "#C84B31"
    base[INSENSITIVE] = "#09090B"

    text[NORMAL]      = "#ECEBE6"
    text[PRELIGHT]    = "#FFFFFF"
    text[ACTIVE]      = "#FFFFFF"
    text[SELECTED]    = "#FFFFFF"
    text[INSENSITIVE] = "#6E6D68"
}
class "GtkWidget" style "meizu-dark"
GTK2RC

cat >/root/.gtkrc-2.0 <<'USERGTK2'
gtk-theme-name="Meizu-OLED-Dark"
gtk-font-name="Noto Sans CJK SC 10"
USERGTK2

# 4. Compositor-free pure OLED #000000 "玄墨 · 石墨" GTK3 CSS (403 PPI smartphone touch sizing!)
#    Note: xfce4-panel caps panel size at 128px max, so Dock button vertical budget must fit <=128px!
if [ -x /usr/local/bin/chrome ]; then
    DOCK_BTN_W=144
    DOCK_MARGIN_X=8
else
    DOCK_BTN_W=180
    DOCK_MARGIN_X=12
fi
mkdir -p /root/.config/gtk-3.0
cat >/root/.config/gtk-3.0/gtk.css <<CSS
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
    border-radius: 16px;
    box-shadow: none;
    margin: 4px 4px;
    padding: 4px 12px;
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
    letter-spacing: 0.5px;
}

#applicationmenu-button,
#clock-button,
.xfce4-panel .tasklist button {
    min-height: 64px;
    padding: 0 16px;
    margin: 12px 5px 8px 5px;
    border-radius: 16px;
    background-color: transparent;
    border: none;
}

#applicationmenu-button {
    margin-left: 68px;
}

#applicationmenu-button label {
    font-size: 30px;
}

#clock-button {
    margin-left: 0px;
    margin-right: 68px;
    padding-left: 0px;
    padding-right: 8px;
}

#clock-button label {
    font-size: 30px;
}

/* Tasklist: matte graphite active surface + subtle 2.5px warm off-white underline */
.xfce4-panel .tasklist button {
    padding: 0 12px;
    min-width: 76px;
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
    box-shadow: inset 0 -3px 0 #ECEBE6;
    color: #ECEBE6;
}

/* Bottom Dock: tactile matte-graphite smartphone cards across all 4/5 launcher IDs (128px panel height) */
#launcher-13 button,
#launcher-14 button,
#launcher-15 button,
#launcher-19 button,
#launcher-20 button {
    min-width: ${DOCK_BTN_W}px;
    min-height: 0;
    padding: 10px 16px;
    margin: 10px ${DOCK_MARGIN_X}px 16px ${DOCK_MARGIN_X}px;
    background-color: #131317;
    border: 1px solid #26262E;
    border-radius: 24px;
}

#launcher-13 button:hover,
#launcher-14 button:hover,
#launcher-15 button:hover,
#launcher-19 button:hover {
    background-color: #1D1D23;
    border-color: #363642;
}

#launcher-13 button:active,
#launcher-14 button:active,
#launcher-15 button:active,
#launcher-19 button:active {
    background-color: #272730;
    border-color: #C84B31;
}

#launcher-20 button {
    background-color: #171111;
    border-color: #342220;
}

#launcher-20 button:hover,
#launcher-20 button:active {
    background-color: #261614;
    border-color: #C84B31;
}

#separator-23 {
    color: #2E2E36;
    margin: 28px 10px 34px 10px;
    min-width: 1px;
}

VteTerminal,
vte-terminal {
    padding: 14px 16px;
}

/* Restrained OLED infobar & root warnings (overrides Mousepad pink banner at user priority!) */
@define-color error_color #3D2422;
@define-color warning_color #3A2E1E;

infobar,
window infobar,
infobar > revealer > box,
infobar > box,
infobar.warning,
infobar.warning > revealer > box,
infobar.error,
infobar.error > revealer > box,
infobar.info,
infobar.info > revealer > box,
infobar.question,
infobar.question > revealer > box {
    background-color: #161313;
    background-image: none;
    border-top: none;
    border-left: none;
    border-right: none;
    border-bottom: 1px solid #302422;
    color: #BEB8B4;
    min-height: 36px;
    padding: 8px 14px;
    box-shadow: none;
}
infobar label,
infobar image {
    color: #BEB8B4;
    font-size: 18px;
}

/* Touch-sized menus, scrollbars, entries, buttons & scaled icons across all GTK3 apps */
menu,
.menu {
    background-color: #101012;
    border: 1px solid #26262A;
    border-radius: 16px;
    padding: 8px 6px;
    color: #ECEBE6;
}
menu menuitem,
.menu menuitem,
modelbutton {
    min-height: 62px;
    padding: 12px 24px;
    border-radius: 14px;
    font-size: 26px;
}
menu menuitem image,
.menu menuitem image {
    -gtk-icon-transform: scale(1.6);
    min-width: 36px;
    min-height: 36px;
    margin-right: 16px;
}
toolbar button,
.primary-toolbar button,
toolbutton button,
headerbar button {
    min-width: 60px;
    min-height: 60px;
    padding: 6px 12px;
}
toolbar button image,
.primary-toolbar button image,
toolbutton image,
headerbar button image,
.path-bar button image {
    -gtk-icon-transform: scale(1.7);
    min-width: 34px;
    min-height: 34px;
}
.sidebar row {
    min-height: 56px;
    padding: 6px 12px;
}
treeview.view {
    padding: 6px 4px;
}
treeview.view row,
treeview.view cell {
    padding-top: 10px;
    padding-bottom: 10px;
}
checkbutton check,
radiobutton radio {
    min-width: 28px;
    min-height: 28px;
}
switch slider {
    min-width: 34px;
    min-height: 34px;
}
menu menuitem:hover,
.menu menuitem:hover,
modelbutton:hover {
    background-color: #1F1F24;
    color: #FFFFFF;
}
scrollbar slider {
    min-width: 12px;
    min-height: 52px;
    border-radius: 6px;
}
entry {
    min-height: 50px;
    padding: 6px 12px;
}
CSS

# GTK4 / libadwaita OLED dark configuration (fixes white File Roller window!)
mkdir -p /root/.config/gtk-4.0
cat >/root/.config/gtk-4.0/settings.ini <<'GTK4INI'
[Settings]
gtk-application-prefer-dark-theme=1
gtk-icon-theme-name=ubuntu-mono-dark
gtk-font-name=Noto Sans CJK SC 10
gtk-double-click-time=450
gtk-double-click-distance=36
gtk-dnd-drag-threshold=20
GTK4INI

cat >/root/.config/gtk-4.0/gtk.css <<'GTK4CSS'
@define-color window_bg_color #0E0E11;
@define-color window_fg_color #ECEBE6;
@define-color view_bg_color #0A0A0C;
@define-color view_fg_color #ECEBE6;
@define-color headerbar_bg_color #121216;
@define-color headerbar_fg_color #ECEBE6;
@define-color headerbar_border_color #24242C;
@define-color card_bg_color #15151A;
@define-color card_fg_color #ECEBE6;
@define-color dialog_bg_color #121216;
@define-color dialog_fg_color #ECEBE6;
@define-color popover_bg_color #15151A;
@define-color popover_fg_color #ECEBE6;
@define-color sidebar_bg_color #0F0F13;
@define-color sidebar_fg_color #D8D7D2;
@define-color accent_color #DF7665;
@define-color accent_bg_color #C84B31;
@define-color accent_fg_color #FFFFFF;
@define-color destructive_bg_color #8C2820;
@define-color destructive_fg_color #FFFFFF;

window,
.background {
    background-color: #0E0E11;
    color: #ECEBE6;
}
headerbar {
    background-color: #121216;
    color: #ECEBE6;
    border-bottom: 1px solid #24242C;
    min-height: 68px;
}
headerbar button {
    min-width: 52px;
    min-height: 52px;
    border-radius: 12px;
}
GTK4CSS

cat >/root/.config/gtk-3.0/settings.ini <<'GTKINI'
[Settings]
gtk-theme-name=Meizu-OLED-Dark
gtk-icon-theme-name=ubuntu-mono-dark
gtk-font-name=Noto Sans CJK SC 10
gtk-icon-sizes=gtk-menu=42,42:gtk-small-toolbar=44,44:gtk-large-toolbar=52,52:gtk-button=40,40:gtk-dnd=64,64:gtk-dialog=64,64
gtk-toolbar-icon-size=GTK_ICON_SIZE_LARGE_TOOLBAR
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

# 5.5. Preseed XFCE4 XML configs directly (used by --preseed BEFORE startxfce4 so panel-1/panel-2
#      render at exact 96px/128px OLED dark styling on frame 1 — zero 26px/48px flicker or pkill race!)
if [ "$MODE" = "--preseed" ]; then
    XML_DIR=/root/.config/xfce4/xfconf/xfce-perchannel-xml
    mkdir -p "$XML_DIR" \
             /root/.config/xfce4/panel/launcher-13 \
             /root/.config/xfce4/panel/launcher-14 \
             /root/.config/xfce4/panel/launcher-15 \
             /root/.config/xfce4/panel/launcher-19 \
             /root/.config/xfce4/panel/launcher-20 \
             /root/.config/xfce4/terminal \
             /root/.local/share/applications

    if [ ! -x /usr/local/bin/chrome ]; then
        for dead in chromium.desktop xfce4-web-browser.desktop m1973-chrome.desktop; do
            printf '[Desktop Entry]\nType=Application\nName=Hidden\nNoDisplay=true\nHidden=true\n' > "/root/.local/share/applications/$dead"
        done
    fi
    if [ ! -x /usr/bin/thunderbird ] && [ ! -x /usr/bin/claws-mail ]; then
        printf '[Desktop Entry]\nType=Application\nName=Hidden\nNoDisplay=true\nHidden=true\n' > /root/.local/share/applications/xfce4-mail-reader.desktop
    fi

    # Unified top-right OLED Wi-Fi & BT icons are rendered natively inside hw_buttons.py;
    # suppress desktop nm-applet & blueman autostart permanently.
    mkdir -p /root/.config/autostart
    printf '[Desktop Entry]\nType=Application\nHidden=true\n' > /root/.config/autostart/nm-applet.desktop
    printf '[Desktop Entry]\nType=Application\nHidden=true\n' > /root/.config/autostart/blueman.desktop

    # Keep X-XFCE-SettingsDialog entries visible inside xfce4-settings-manager ("高级设置")
    # because xfce-applications.menu only <Include>s M1973Core/M1973Tools/M1973Settings anyway!
    RESTORE_SETTINGS="blueman-adapters.desktop org.pulseaudio.pavucontrol.desktop org.xfce.mousepad-settings.desktop panel-preferences.desktop xfce-backdrop-settings.desktop xfce-display-settings.desktop xfce-keyboard-settings.desktop xfce-mouse-settings.desktop xfce-session-settings.desktop xfce-ui-settings.desktop xfce-wm-settings.desktop xfce-wmtweaks-settings.desktop xfce-workspaces-settings.desktop xfce4-accessibility-settings.desktop xfce4-color-settings.desktop xfce4-mime-settings.desktop xfce4-notifyd-config.desktop xfce4-power-manager-settings.desktop xfce4-settings-editor.desktop"
    for r in $RESTORE_SETTINGS; do
        rm -f "/root/.local/share/applications/$r"
    done
    # Hide only broken, duplicate, or desktop-only app clutter
    HIDE_LIST="blueman-manager.desktop gcr-prompter.desktop gcr-viewer.desktop htop.desktop nm-applet.desktop nm-connection-editor.desktop onboard-settings.desktop onboard.desktop panel-desktop-handler.desktop thunar-bulk-rename.desktop xfce4-about.desktop xfce4-appfinder.desktop xfce4-mail-reader.desktop xfce4-run.desktop xfce4-session-logout.desktop xfce4-terminal.desktop xfce4-web-browser.desktop xfce4-screenshooter.desktop"
    for h in $HIDE_LIST; do
        printf '[Desktop Entry]\nType=Application\nName=Hidden\nNoDisplay=true\nHidden=true\n' > "/root/.local/share/applications/$h"
    done
    # Clean phone-first Chinese overrides with unified meizu-ink monochrome SVG icons!
    cat >"/root/.local/share/applications/xfce4-terminal-emulator.desktop" <<'DESK'
[Desktop Entry]
Type=Application
Name=终端
Name[zh_CN]=终端
Comment=打开命令行终端
Exec=xfce4-terminal --working-directory=/root --default-working-directory=/root --geometry=60x21+72+120 --command="/bin/bash -l"
Icon=/usr/share/icons/meizu-ink/terminal.svg
Categories=M1973Core;
Terminal=false
DESK
    cat >"/root/.local/share/applications/xfce4-file-manager.desktop" <<'DESK'
[Desktop Entry]
Type=Application
Name=文件
Name[zh_CN]=文件
Comment=浏览手机文件与目录
Exec=thunar
Icon=/usr/share/icons/meizu-ink/files.svg
Categories=M1973Core;
Terminal=false
DESK
    cat >"/root/.local/share/applications/m1973-keyboard.desktop" <<'DESK'
[Desktop Entry]
Type=Application
Name=触控键盘
Name[zh_CN]=触控键盘
Comment=呼出或收起中文拼音触控键盘
Exec=/usr/local/bin/toggle_osk.sh
Icon=/usr/share/icons/meizu-ink/keyboard.svg
Categories=M1973Core;
Terminal=false
DESK
    cat >"/root/.local/share/applications/m1973-screenshot.desktop" <<'DESK'
[Desktop Entry]
Type=Application
Name=截屏
Name[zh_CN]=截屏
Comment=全屏或延时截图保存到 Pictures
Exec=/usr/local/bin/m1973-screenshot.py
Icon=/usr/share/icons/meizu-ink/screenshot.svg
Categories=M1973Core;
Terminal=false
DESK
    cat >"/root/.local/share/applications/org.xfce.mousepad.desktop" <<'DESK'
[Desktop Entry]
Type=Application
Name=文本编辑
Name[zh_CN]=文本编辑
Comment=查看与编辑文本、配置文件
Exec=mousepad %F
Icon=/usr/share/icons/meizu-ink/text.svg
Categories=M1973Tools;
Terminal=false
DESK
    cat >"/root/.local/share/applications/org.xfce.ristretto.desktop" <<'DESK'
[Desktop Entry]
Type=Application
Name=图片查看
Name[zh_CN]=图片查看
Comment=浏览截图与照片
Exec=ristretto %F
Icon=/usr/share/icons/meizu-ink/image.svg
Categories=M1973Tools;
Terminal=false
DESK
    cat >"/root/.local/share/applications/org.gnome.FileRoller.desktop" <<'DESK'
[Desktop Entry]
Type=Application
Name=压缩包
Name[zh_CN]=压缩包
Comment=解压与打包 zip / tar / gz
Exec=env GSK_RENDERER=cairo LIBGL_ALWAYS_SOFTWARE=1 file-roller %U
Icon=/usr/share/icons/meizu-ink/archive.svg
Categories=M1973Tools;
Terminal=false
DESK
    cat >"/root/.local/share/applications/xfce4-taskmanager.desktop" <<'DESK'
[Desktop Entry]
Type=Application
Name=任务管理
Name[zh_CN]=任务管理
Comment=查看 CPU、内存与进程占用
Exec=xfce4-taskmanager
Icon=/usr/share/icons/meizu-ink/task.svg
Categories=M1973Tools;
Terminal=false
DESK
    cat >"/root/.local/share/applications/m1973-wifi.desktop" <<'DESK'
[Desktop Entry]
Type=Application
Name=Wi-Fi 与网络
Name[zh_CN]=Wi-Fi 与网络
Comment=扫描与连接无线网络
Exec=/usr/local/bin/wifi_settings.sh
Icon=/usr/share/icons/meizu-ink/wifi.svg
Categories=M1973Settings;
Terminal=false
DESK
    cat >"/root/.local/share/applications/m1973-bluetooth.desktop" <<'DESK'
[Desktop Entry]
Type=Application
Name=蓝牙设备
Name[zh_CN]=蓝牙设备
Comment=扫描并连接蓝牙耳机与外设
Exec=/usr/local/bin/bt_settings.sh
Icon=/usr/share/icons/meizu-ink/bluetooth.svg
Categories=M1973Settings;
Terminal=false
DESK
    cat >"/root/.local/share/applications/m1973-display.desktop" <<'DESK'
[Desktop Entry]
Type=Application
Name=显示与旋转
Name[zh_CN]=显示与旋转
Comment=调节亮度与四向屏幕旋转
Exec=/usr/local/bin/m1973-display.py
Icon=/usr/share/icons/meizu-ink/display.svg
Categories=M1973Settings;
Terminal=false
DESK
    cat >"/root/.local/share/applications/m1973-sound.desktop" <<'DESK'
[Desktop Entry]
Type=Application
Name=声音与音量
Name[zh_CN]=声音与音量
Comment=调节音量与查看音频状态
Exec=/usr/local/bin/sound_settings.sh
Icon=/usr/share/icons/meizu-ink/sound.svg
Categories=M1973Settings;
Terminal=false
DESK
    cat >"/root/.local/share/applications/m1973-about.desktop" <<'DESK'
[Desktop Entry]
Type=Application
Name=关于本机
Name[zh_CN]=关于本机
Comment=查看内核与硬件适配状态
Exec=/usr/local/bin/m1973-about.py
Icon=/usr/share/icons/meizu-ink/about.svg
Categories=M1973Settings;
Terminal=false
DESK
    cat >"/root/.local/share/applications/m1973-power.desktop" <<'DESK'
[Desktop Entry]
Type=Application
Name=控制中心
Name[zh_CN]=控制中心
Comment=息屏、旋转、重启与关机
Exec=sh -c 'pkill -USR1 -f /usr/local/bin/hw_buttons.py || exec xfce4-session-logout'
Icon=/usr/share/icons/meizu-ink/power.svg
Categories=M1973Settings;
Terminal=false
DESK
    cat >"/root/.local/share/applications/xfce-settings-manager.desktop" <<'DESK'
[Desktop Entry]
Type=Application
Name=高级设置
Name[zh_CN]=高级设置
Comment=系统底层 XFCE 设置入口
Exec=xfce4-settings-manager
Icon=/usr/share/icons/meizu-ink/settings.svg
Categories=M1973Settings;
Terminal=false
DESK

    mkdir -p /root/.config/menus /root/.local/share/desktop-directories
    cat >"/root/.local/share/desktop-directories/m1973-tools.directory" <<'DIR'
[Desktop Entry]
Type=Directory
Name=实用工具
Name[zh_CN]=实用工具
Icon=/usr/share/icons/meizu-ink/text.svg
DIR
    cat >"/root/.local/share/desktop-directories/m1973-settings.directory" <<'DIR'
[Desktop Entry]
Type=Directory
Name=系统设置
Name[zh_CN]=系统设置
Icon=/usr/share/icons/meizu-ink/settings.svg
DIR
    cat >"/root/.config/menus/xfce-applications.menu" <<'MENU'
<!DOCTYPE Menu PUBLIC "-//freedesktop//DTD Menu 1.0//EN"
  "http://www.freedesktop.org/standards/menu-spec/1.0/menu.dtd">
<Menu>
  <Name>Applications</Name>
  <DefaultAppDirs/>
  <DefaultDirectoryDirs/>
  <Include>
    <Category>M1973Core</Category>
  </Include>
  <Separator/>
  <Menu>
    <Name>实用工具</Name>
    <Directory>m1973-tools.directory</Directory>
    <Include>
      <Category>M1973Tools</Category>
    </Include>
  </Menu>
  <Menu>
    <Name>系统设置</Name>
    <Directory>m1973-settings.directory</Directory>
    <Include>
      <Category>M1973Settings</Category>
    </Include>
  </Menu>
  <Layout>
    <Filename>xfce4-terminal-emulator.desktop</Filename>
    <Filename>xfce4-file-manager.desktop</Filename>
    <Filename>m1973-keyboard.desktop</Filename>
    <Filename>m1973-screenshot.desktop</Filename>
    <Separator/>
    <Menuname>实用工具</Menuname>
    <Menuname>系统设置</Menuname>
  </Layout>
</Menu>
MENU

    # Preseed phone-first dark configs for Ristretto & Task Manager & Mousepad
    cat >"$XML_DIR/ristretto.xml" <<'XMLRIS'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="ristretto" version="1.0">
  <property name="window" type="empty">
    <property name="width" type="uint" value="960"/>
    <property name="height" type="uint" value="1360"/>
    <property name="bgcolor-override" type="bool" value="true"/>
    <property name="bgcolor" type="array">
      <value type="double" value="0.04"/>
      <value type="double" value="0.04"/>
      <value type="double" value="0.05"/>
      <value type="double" value="1"/>
    </property>
    <property name="thumbnails" type="empty">
      <property name="show" type="bool" value="false"/>
    </property>
  </property>
</channel>
XMLRIS
    cat >"$XML_DIR/xfce4-taskmanager.xml" <<'XMLTM'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-taskmanager" version="1.0">
  <property name="window-width" type="int" value="1024"/>
  <property name="window-height" type="int" value="1280"/>
  <property name="show-all-processes" type="bool" value="true"/>
  <property name="columns" type="empty">
    <property name="column-pid" type="bool" value="false"/>
    <property name="column-ppid" type="bool" value="false"/>
    <property name="column-state" type="bool" value="false"/>
    <property name="column-vsz" type="bool" value="false"/>
    <property name="column-uid" type="bool" value="false"/>
    <property name="column-prio" type="bool" value="false"/>
    <property name="column-cpu" type="bool" value="true"/>
    <property name="column-rss" type="bool" value="true"/>
    <property name="column-group-rss" type="bool" value="false"/>
    <property name="column-group-cpu" type="bool" value="false"/>
    <property name="column-time" type="bool" value="false"/>
  </property>
</channel>
XMLTM
    mkdir -p /root/.config/Mousepad
    cat >"/root/.config/Mousepad/settings.conf" <<'MPCONF'
[preferences]
view-color-scheme=oblivion
view-font-name=DejaVu Sans Mono 9
view-show-line-numbers=true
view-word-wrap=true
window-width=960
window-height=1320
MPCONF
    # Tell Mousepad & File Roller via GSettings if dbus/dconf exists
    mkdir -p /root/.config/xfce4/panel

    cat >/root/.config/xfce4/panel/launcher-13/m1973-terminal.desktop <<'EOF'
[Desktop Entry]
Version=1.0
Type=Application
Name=终端
Exec=xfce4-terminal --working-directory=/root --default-working-directory=/root --geometry=60x21+72+120 --command="/bin/bash -l"
Path=/root
Icon=/usr/share/icons/meizu-ink/terminal.svg
Terminal=false
EOF
    [ -f /usr/share/applications/xfce4-terminal.desktop ] && sed -i 's|^Exec=xfce4-terminal.*|Exec=xfce4-terminal --working-directory=/root --default-working-directory=/root --geometry=60x21+72+120 --command="/bin/bash -l"|' /usr/share/applications/xfce4-terminal.desktop 2>/dev/null || true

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
MiscResizeOnZoom=FALSE
MiscMouseWheelZoom=TRUE
MiscRewrapOnResize=TRUE
UseDefaultWorkingDir=TRUE
DefaultWorkingDir=/root
CommandLoginShell=TRUE
TERM

    CHROME_XML=""
    [ -x /usr/local/bin/chrome ] && CHROME_XML='        <value type="int" value="15"/>'

    cat >"$XML_DIR/xfce4-panel.xml" <<XMLPANEL
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-panel" version="1.0">
  <property name="configver" type="int" value="2"/>
  <property name="panels" type="array">
    <value type="int" value="1"/>
    <value type="int" value="2"/>
    <property name="dark-mode" type="bool" value="true"/>
    <property name="panel-1" type="empty">
      <property name="mode" type="uint" value="0"/>
      <property name="position" type="string" value="p=6;x=0;y=0"/>
      <property name="position-locked" type="bool" value="true"/>
      <property name="size" type="uint" value="96"/>
      <property name="nrows" type="uint" value="1"/>
      <property name="length" type="uint" value="100"/>
      <property name="length-adjust" type="bool" value="false"/>
      <property name="autohide-behavior" type="uint" value="0"/>
      <property name="background-style" type="uint" value="0"/>
      <property name="icon-size" type="uint" value="44"/>
      <property name="plugin-ids" type="array">
        <value type="int" value="1"/>
        <value type="int" value="2"/>
        <value type="int" value="3"/>
        <value type="int" value="6"/>
        <value type="int" value="8"/>
      </property>
    </property>
    <property name="panel-2" type="empty">
      <property name="mode" type="uint" value="0"/>
      <property name="position" type="string" value="p=8;x=0;y=0"/>
      <property name="position-locked" type="bool" value="true"/>
      <property name="size" type="uint" value="128"/>
      <property name="nrows" type="uint" value="1"/>
      <property name="length" type="uint" value="100"/>
      <property name="length-adjust" type="bool" value="false"/>
      <property name="autohide-behavior" type="uint" value="0"/>
      <property name="background-style" type="uint" value="0"/>
      <property name="icon-size" type="uint" value="64"/>
      <property name="plugin-ids" type="array">
        <value type="int" value="21"/>
        <value type="int" value="13"/>
        <value type="int" value="14"/>
${CHROME_XML}
        <value type="int" value="23"/>
        <value type="int" value="19"/>
        <value type="int" value="20"/>
        <value type="int" value="22"/>
      </property>
    </property>
  </property>
  <property name="plugins" type="empty">
    <property name="plugin-1" type="string" value="applicationsmenu">
      <property name="button-title" type="string" value=" 应用"/>
      <property name="show-button-title" type="bool" value="true"/>
      <property name="button-icon" type="string" value="/usr/share/icons/meizu-ink/apps.svg"/>
      <property name="custom-menu" type="bool" value="true"/>
      <property name="custom-menu-file" type="string" value="/root/.config/menus/xfce-applications.menu"/>
    </property>
    <property name="plugin-2" type="string" value="tasklist">
      <property name="flat-buttons" type="bool" value="false"/>
      <property name="show-handle" type="bool" value="false"/>
      <property name="grouping" type="uint" value="1"/>
      <property name="show-labels" type="bool" value="false"/>
    </property>
    <property name="plugin-3" type="string" value="separator">
      <property name="expand" type="bool" value="true"/>
      <property name="style" type="uint" value="0"/>
    </property>
    <property name="plugin-6" type="string" value="systray">
      <property name="symbolic-icons" type="bool" value="false"/>
      <property name="square-icons" type="bool" value="true"/>
      <property name="icon-size" type="int" value="38"/>
    </property>
    <property name="plugin-8" type="string" value="clock">
      <property name="mode" type="uint" value="2"/>
      <property name="digital-time-format" type="string" value="%H:%M"/>
      <property name="digital-layout" type="uint" value="3"/>
      <property name="digital-time-font" type="string" value="Noto Sans CJK SC Bold 10"/>
    </property>
    <property name="plugin-13" type="string" value="launcher">
      <property name="items" type="array"><value type="string" value="m1973-terminal.desktop"/></property>
    </property>
    <property name="plugin-14" type="string" value="launcher">
      <property name="items" type="array"><value type="string" value="m1973-files.desktop"/></property>
    </property>
    <property name="plugin-15" type="string" value="launcher">
      <property name="items" type="array"><value type="string" value="m1973-chrome.desktop"/></property>
    </property>
    <property name="plugin-19" type="string" value="launcher">
      <property name="items" type="array"><value type="string" value="m1973-keyboard.desktop"/></property>
    </property>
    <property name="plugin-20" type="string" value="launcher">
      <property name="items" type="array"><value type="string" value="m1973-power.desktop"/></property>
    </property>
    <property name="plugin-21" type="string" value="separator">
      <property name="expand" type="bool" value="true"/>
      <property name="style" type="uint" value="0"/>
    </property>
    <property name="plugin-22" type="string" value="separator">
      <property name="expand" type="bool" value="true"/>
      <property name="style" type="uint" value="0"/>
    </property>
    <property name="plugin-23" type="string" value="separator">
      <property name="expand" type="bool" value="false"/>
      <property name="style" type="uint" value="1"/>
    </property>
  </property>
</channel>
XMLPANEL

    cat >"$XML_DIR/xfwm4.xml" <<'XMLWM'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfwm4" version="1.0">
  <property name="general" type="empty">
    <property name="theme" type="string" value="Meizu-OLED-Dark"/>
    <property name="title_font" type="string" value="Noto Sans CJK SC Bold 9.5"/>
    <property name="button_layout" type="string" value="|HMC"/>
    <property name="use_compositing" type="bool" value="false"/>
    <property name="placement_ratio" type="int" value="100"/>
    <property name="margin_top" type="int" value="108"/>
    <property name="margin_bottom" type="int" value="140"/>
    <property name="margin_left" type="int" value="24"/>
    <property name="margin_right" type="int" value="24"/>
  </property>
</channel>
XMLWM

    cat >"$XML_DIR/xsettings.xml" <<'XMLXS'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xsettings" version="1.0">
  <property name="Gdk" type="empty">
    <property name="WindowScalingFactor" type="int" value="1"/>
  </property>
  <property name="Xft" type="empty">
    <property name="DPI" type="int" value="256"/>
    <property name="Antialias" type="int" value="1"/>
    <property name="HintStyle" type="string" value="hintslight"/>
    <property name="RGBA" type="string" value="none"/>
  </property>
  <property name="Net" type="empty">
    <property name="ThemeName" type="string" value="Meizu-OLED-Dark"/>
    <property name="DoubleClickTime" type="int" value="450"/>
    <property name="DoubleClickDistance" type="int" value="36"/>
    <property name="DndDragThreshold" type="int" value="20"/>
  </property>
  <property name="Gtk" type="empty">
    <property name="FontName" type="string" value="Noto Sans CJK SC 10"/>
    <property name="IconSizes" type="string" value="gtk-menu=32,32:gtk-small-toolbar=36,36:gtk-large-toolbar=48,48:gtk-button=36,36:gtk-dnd=64,64:gtk-dialog=64,64"/>
    <property name="EnableAccessibility" type="bool" value="true"/>
  </property>
</channel>
XMLXS

    cat >"$XML_DIR/xfce4-desktop.xml" <<XMLDESK
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-desktop" version="1.0">
  <property name="desktop-icons" type="empty">
    <property name="style" type="int" value="0"/>
  </property>
  <property name="backdrop" type="empty">
    <property name="single-workspace-mode" type="bool" value="true"/>
    <property name="single-workspace-number" type="int" value="0"/>
    <property name="screen0" type="empty">
      <property name="monitor0" type="empty"><property name="workspace0" type="empty"><property name="last-image" type="string" value="${WALLPAPER_PATH}"/><property name="image-style" type="int" value="5"/><property name="color-style" type="int" value="0"/></property></property>
      <property name="monitorDSI-1" type="empty"><property name="workspace0" type="empty"><property name="last-image" type="string" value="${WALLPAPER_PATH}"/><property name="image-style" type="int" value="5"/><property name="color-style" type="int" value="0"/></property></property>
      <property name="monitorNone-1" type="empty"><property name="workspace0" type="empty"><property name="last-image" type="string" value="${WALLPAPER_PATH}"/><property name="image-style" type="int" value="5"/><property name="color-style" type="int" value="0"/></property></property>
      <property name="monitorNone" type="empty"><property name="workspace0" type="empty"><property name="last-image" type="string" value="${WALLPAPER_PATH}"/><property name="image-style" type="int" value="5"/><property name="color-style" type="int" value="0"/></property></property>
      <property name="monitordefault" type="empty"><property name="workspace0" type="empty"><property name="last-image" type="string" value="${WALLPAPER_PATH}"/><property name="image-style" type="int" value="5"/><property name="color-style" type="int" value="0"/></property></property>
      <property name="monitorFBDev" type="empty"><property name="workspace0" type="empty"><property name="last-image" type="string" value="${WALLPAPER_PATH}"/><property name="image-style" type="int" value="5"/><property name="color-style" type="int" value="0"/></property></property>
    </property>
  </property>
</channel>
XMLDESK

    cat >"$XML_DIR/xfce4-settings-manager.xml" <<'XMLSM'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-settings-manager" version="1.0">
  <property name="last" type="empty">
    <property name="window-width" type="int" value="1020"/>
    <property name="window-height" type="int" value="1360"/>
  </property>
</channel>
XMLSM
    cat >"$XML_DIR/thunar.xml" <<'XMLTH'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="thunar" version="1.0">
  <property name="misc-single-click" type="bool" value="true"/>
  <property name="misc-single-click-timeout" type="uint" value="0"/>
  <property name="misc-show-root-warning" type="bool" value="false"/>
  <property name="last-menubar-visible" type="bool" value="false"/>
  <property name="misc-remember-geometry" type="bool" value="true"/>
  <property name="last-window-width" type="int" value="1020"/>
  <property name="last-window-height" type="int" value="1420"/>
  <property name="last-window-maximized" type="bool" value="false"/>
  <property name="last-separator-position" type="int" value="285"/>
  <property name="last-icon-view-zoom-level" type="string" value="THUNAR_ZOOM_LEVEL_150_PERCENT"/>
  <property name="last-details-view-zoom-level" type="string" value="THUNAR_ZOOM_LEVEL_150_PERCENT"/>
  <property name="last-details-view-visible-columns" type="string" value="THUNAR_COLUMN_NAME,THUNAR_COLUMN_SIZE"/>
  <property name="last-details-view-fixed-columns" type="bool" value="false"/>
  <property name="shortcuts-icon-size" type="string" value="THUNAR_ICON_SIZE_48"/>
  <property name="tree-icon-size" type="string" value="THUNAR_ICON_SIZE_32"/>
  <property name="misc-text-beside-icons" type="bool" value="false"/>
  <property name="last-view" type="string" value="ThunarDetailsView"/>
</channel>
XMLTH

    cat >"$XML_DIR/xfce4-power-manager.xml" <<'XMLPM'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-power-manager" version="1.0">
  <property name="xfce4-power-manager" type="empty">
    <property name="power-button-action" type="uint" value="3"/>
    <property name="inactivity-on-ac" type="uint" value="0"/>
    <property name="inactivity-on-battery" type="uint" value="0"/>
    <property name="dpms-enabled" type="bool" value="false"/>
  </property>
</channel>
XMLPM

    cat >"$XML_DIR/xfce4-terminal.xml" <<'XMLTERM'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-terminal" version="1.0">
  <property name="color-foreground" type="string" value="#E6E5E0"/>
  <property name="color-background" type="string" value="#0B0B0C"/>
  <property name="color-cursor" type="string" value="#C84B31"/>
  <property name="font-name" type="string" value="DejaVu Sans Mono 7"/>
  <property name="misc-default-geometry" type="string" value="60x21+72+120"/>
  <property name="scrolling-bar" type="string" value="TERMINAL_SCROLLBAR_NONE"/>
  <property name="misc-menubar-default" type="bool" value="false"/>
  <property name="misc-borders-default" type="bool" value="true"/>
  <property name="misc-resize-on-zoom" type="bool" value="false"/>
  <property name="misc-mouse-wheel-zoom" type="bool" value="true"/>
  <property name="misc-rewrap-on-resize" type="bool" value="true"/>
  <property name="use-default-working-dir" type="bool" value="true"/>
  <property name="default-working-dir" type="string" value="/root"/>
  <property name="command-login-shell" type="bool" value="true"/>
</channel>
XMLTERM
    # Seed .Xresources so frame-1 X11 / XFCE4 apps see 256 DPI before xfsettingsd finishes
    cat >/root/.Xresources <<'XRES'
Xft.dpi: 256
Xft.antialias: 1
Xft.hintstyle: hintslight
Xft.rgba: none
XRES
    echo "RICE_PRESEED_OK"
    exit 0
fi

xfconf-query -c xsettings -p /Gdk/WindowScalingFactor -n -t int -s 1
xfconf-query -c xsettings -p /Xft/DPI -n -t int -s 256
xfconf-query -c xsettings -p /Xft/Antialias -n -t int -s 1
xfconf-query -c xsettings -p /Xft/HintStyle -n -t string -s "hintslight"
xfconf-query -c xsettings -p /Xft/RGBA -n -t string -s "none"
xfconf-query -c xsettings -p /Net/ThemeName -n -t string -s "Meizu-OLED-Dark"
xfconf-query -c xsettings -p /Gtk/FontName -n -t string -s "Noto Sans CJK SC 10"
xfconf-query -c xsettings -p /Gtk/IconSizes -n -t string -s "gtk-menu=32,32:gtk-small-toolbar=36,36:gtk-large-toolbar=48,48:gtk-button=36,36:gtk-dnd=64,64:gtk-dialog=64,64" 2>/dev/null || true
xfconf-query -c xsettings -p /Gtk/EnableAccessibility -n -t bool -s true 2>/dev/null || true
gsettings set org.gnome.desktop.interface toolkit-accessibility true 2>/dev/null || true
# Touch-friendly double-tap & drag thresholds for 403 PPI (default 5px is 0.3mm!)
xfconf-query -c xsettings -p /Net/DoubleClickTime -n -t int -s 450
xfconf-query -c xsettings -p /Net/DoubleClickDistance -n -t int -s 36
xfconf-query -c xsettings -p /Net/DndDragThreshold -n -t int -s 20

# Thunar smartphone touch UX: single-tap opens folders/files immediately + 200% touch icon grid + clean mobile layout!
xfconf-query -c thunar -p /misc-single-click -n -t bool -s true 2>/dev/null || true
xfconf-query -c thunar -p /misc-single-click-timeout -n -t uint -s 0 2>/dev/null || true
xfconf-query -c thunar -p /misc-show-root-warning -n -t bool -s false 2>/dev/null || true
xfconf-query -c thunar -p /last-menubar-visible -n -t bool -s false 2>/dev/null || true
xfconf-query -c thunar -p /misc-remember-geometry -n -t bool -s true 2>/dev/null || true
xfconf-query -c thunar -p /last-window-width -n -t int -s 1020 2>/dev/null || true
xfconf-query -c thunar -p /last-window-height -n -t int -s 1420 2>/dev/null || true
xfconf-query -c thunar -p /last-window-maximized -n -t bool -s false 2>/dev/null || true
xfconf-query -c thunar -p /last-separator-position -n -t int -s 285 2>/dev/null || true
xfconf-query -c thunar -p /last-view -n -t string -s "ThunarDetailsView" 2>/dev/null || true
xfconf-query -c thunar -p /last-details-view-visible-columns -n -t string -s "THUNAR_COLUMN_NAME,THUNAR_COLUMN_SIZE" 2>/dev/null || true
xfconf-query -c thunar -p /last-details-view-fixed-columns -n -t bool -s false 2>/dev/null || true
xfconf-query -c thunar -p /last-icon-view-zoom-level -n -t string -s "THUNAR_ZOOM_LEVEL_150_PERCENT" 2>/dev/null || true
xfconf-query -c thunar -p /last-details-view-zoom-level -n -t string -s "THUNAR_ZOOM_LEVEL_150_PERCENT" 2>/dev/null || true
xfconf-query -c thunar -p /shortcuts-icon-size -n -t string -s "THUNAR_ICON_SIZE_48" 2>/dev/null || true
xfconf-query -c thunar -p /tree-icon-size -n -t string -s "THUNAR_ICON_SIZE_32" 2>/dev/null || true

xfconf-query -c xfwm4 -p /general/theme -n -t string -s "Meizu-OLED-Dark"
xfconf-query -c xfwm4 -p /general/title_font -n -t string -s "Noto Sans CJK SC Bold 9.5"
xfconf-query -c xfwm4 -p /general/button_layout -n -t string -s "|HMC"
xfconf-query -c xfwm4 -p /general/use_compositing -n -t bool -s false
xfconf-query -c xfwm4 -p /general/placement_ratio -n -t int -s 100 2>/dev/null || true
xfconf-query -c xfwm4 -p /general/margin_top -n -t int -s 108
xfconf-query -c xfwm4 -p /general/margin_bottom -n -t int -s 140
xfconf-query -c xfwm4 -p /general/margin_left -n -t int -s 24
xfconf-query -c xfwm4 -p /general/margin_right -n -t int -s 24
xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/power-button-action -n -t uint -s 3 2>/dev/null || true
xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/inactivity-on-ac -n -t uint -s 0 2>/dev/null || true
xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/inactivity-on-battery -n -t uint -s 0 2>/dev/null || true
xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/dpms-enabled -n -t bool -s false 2>/dev/null || true
xfconf-query -c xfce4-keyboard-shortcuts -p /xfwm4/custom/'<Primary><Alt>d' -n -t string -s "show_desktop_key" 2>/dev/null || true

# Clean up dead/missing desktop launchers so Applications menu never shows broken icons
mkdir -p /root/.local/share/applications
if [ ! -x /usr/local/bin/chrome ]; then
    for dead in chromium.desktop xfce4-web-browser.desktop m1973-chrome.desktop; do
        printf '[Desktop Entry]\nType=Application\nName=Hidden\nNoDisplay=true\nHidden=true\n' > "/root/.local/share/applications/$dead"
    done
fi
if [ ! -x /usr/bin/thunderbird ] && [ ! -x /usr/bin/claws-mail ]; then
    printf '[Desktop Entry]\nType=Application\nName=Hidden\nNoDisplay=true\nHidden=true\n' > /root/.local/share/applications/xfce4-mail-reader.desktop
fi

# 6. Top bar: frameless OLED typography (∷ 应用 | grouped tasklist | spacer | symbolic tray | clock)
pkill -x xfce4-panel 2>/dev/null || true
for _ in $(seq 1 15); do
    pgrep -x xfce4-panel >/dev/null 2>&1 || break
    sleep 0.15
done
xfconf-query -c xfce4-panel -p /panels/dark-mode -n -t bool -s true
set_xfconf_uint xfce4-panel /panels/panel-1/mode 0
set_xfconf_uint xfce4-panel /panels/panel-1/size 96
set_xfconf_uint xfce4-panel /panels/panel-1/nrows 1
set_xfconf_uint xfce4-panel /panels/panel-1/length 100
xfconf-query -c xfce4-panel -p /panels/panel-1/length-adjust -n -t bool -s false
set_xfconf_uint xfce4-panel /panels/panel-1/autohide-behavior 0
xfconf-query -c xfce4-panel -p /panels/panel-1/position -n -t string -s "p=6;x=0;y=0"
xfconf-query -c xfce4-panel -p /panels/panel-1/position-locked -n -t bool -s true
set_xfconf_uint xfce4-panel /panels/panel-1/background-style 0
set_xfconf_uint xfce4-panel /panels/panel-1/icon-size 44

xfconf-query -c xfce4-panel -p /plugins/plugin-1/button-title -n -t string -s " 应用"
xfconf-query -c xfce4-panel -p /plugins/plugin-1/show-button-title -n -t bool -s true
xfconf-query -c xfce4-panel -p /plugins/plugin-1/button-icon -n -t string -s "/usr/share/icons/meizu-ink/apps.svg"
xfconf-query -c xfce4-panel -p /plugins/plugin-2/flat-buttons -n -t bool -s false
xfconf-query -c xfce4-panel -p /plugins/plugin-2/show-handle -n -t bool -s false
set_xfconf_uint xfce4-panel /plugins/plugin-2/grouping 1
xfconf-query -c xfce4-panel -p /plugins/plugin-2/show-labels -n -t bool -s false
xfconf-query -c xfce4-panel -p /plugins/plugin-3 -n -t string -s "separator"
xfconf-query -c xfce4-panel -p /plugins/plugin-3/expand -n -t bool -s true
set_xfconf_uint xfce4-panel /plugins/plugin-3/style 0
xfconf-query -c xfce4-panel -p /plugins/plugin-6/symbolic-icons -n -t bool -s false 2>/dev/null || true
xfconf-query -c xfce4-panel -p /plugins/plugin-6/square-icons -n -t bool -s true 2>/dev/null || true
set_xfconf_int xfce4-panel /plugins/plugin-6/icon-size 38
set_xfconf_uint xfce4-panel /plugins/plugin-8/mode 2
CUR_TFMT=$(xfconf-query -c xfce4-panel -p /plugins/plugin-8/digital-time-format 2>/dev/null || true)
[ -n "$CUR_TFMT" ] || xfconf-query -c xfce4-panel -p /plugins/plugin-8/digital-time-format -n -t string -s "%H:%M"
set_xfconf_uint xfce4-panel /plugins/plugin-8/digital-layout 3
xfconf-query -c xfce4-panel -p /plugins/plugin-8/digital-time-font -n -t string -s "Noto Sans CJK SC Bold 10"
xfconf-query -c xfce4-panel -p /panels/panel-1/plugin-ids -n -a \
    -t int -s 1 -t int -s 2 -t int -s 3 -t int -s 6 -t int -s 8

# 7. Bottom Dock: bold 64px monochrome icons inside 180x102 matte-graphite tactile cards (128px max XFCE panel height!)
#    [ 终端 · 文件 (· 浏览器) ] │ [ 键盘 · 电源 ]
set_xfconf_uint xfce4-panel /panels/panel-2/mode 0
set_xfconf_uint xfce4-panel /panels/panel-2/size 128
set_xfconf_uint xfce4-panel /panels/panel-2/nrows 1
set_xfconf_uint xfce4-panel /panels/panel-2/length 100
xfconf-query -c xfce4-panel -p /panels/panel-2/length-adjust -n -t bool -s false
set_xfconf_uint xfce4-panel /panels/panel-2/autohide-behavior 0
xfconf-query -c xfce4-panel -p /panels/panel-2/position -n -t string -s "p=8;x=0;y=0"
xfconf-query -c xfce4-panel -p /panels/panel-2/position-locked -n -t bool -s true
set_xfconf_uint xfce4-panel /panels/panel-2/background-style 0
set_xfconf_uint xfce4-panel /panels/panel-2/icon-size 64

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
Exec=xfce4-terminal --working-directory=/root --default-working-directory=/root --geometry=60x21+72+120 --command="/bin/bash -l"
Path=/root
Icon=/usr/share/icons/meizu-ink/terminal.svg
Terminal=false
EOF
if [ -f /usr/share/applications/xfce4-terminal.desktop ]; then
    sed -i 's|^Exec=xfce4-terminal.*|Exec=xfce4-terminal --working-directory=/root --default-working-directory=/root --geometry=60x21+72+120 --command="/bin/bash -l"|' /usr/share/applications/xfce4-terminal.desktop 2>/dev/null || true
fi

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
for mon in monitor0 monitorDSI-1 monitorNone-1 monitorNone monitordefault monitorFBDev; do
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

# 9. Charcoal-ink terminal (#0B0B0C + vermilion cursor + zoom inner font without resizing window!)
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
MiscResizeOnZoom=FALSE
MiscMouseWheelZoom=TRUE
MiscRewrapOnResize=TRUE
UseDefaultWorkingDir=TRUE
DefaultWorkingDir=/root
CommandLoginShell=TRUE
TERM
xfconf-query -c xfce4-terminal -p /misc-borders-default -n -t bool -s true 2>/dev/null || true
xfconf-query -c xfce4-terminal -p /misc-menubar-default -n -t bool -s false 2>/dev/null || true
xfconf-query -c xfce4-terminal -p /misc-resize-on-zoom -n -t bool -s false 2>/dev/null || true
xfconf-query -c xfce4-terminal -p /misc-mouse-wheel-zoom -n -t bool -s true 2>/dev/null || true
xfconf-query -c xfce4-terminal -p /misc-rewrap-on-resize -n -t bool -s true 2>/dev/null || true
xfconf-query -c xfce4-terminal -p /use-default-working-dir -n -t bool -s true 2>/dev/null || true
xfconf-query -c xfce4-terminal -p /default-working-dir -n -t string -s "/root" 2>/dev/null || true
xfconf-query -c xfce4-terminal -p /misc-default-working-dir -n -t string -s "/root" 2>/dev/null || true
xfconf-query -c xfce4-terminal -p /command-login-shell -n -t bool -s true 2>/dev/null || true
xfconf-query -c xfce4-terminal -p /scrolling-bar -n -t string -s "TERMINAL_SCROLLBAR_NONE" 2>/dev/null || true
xfconf-query -c xfce4-terminal -p /font-name -n -t string -s "DejaVu Sans Mono 8" 2>/dev/null || true
xfconf-query -c xfce4-terminal -p /color-background -n -t string -s "#0B0B0C" 2>/dev/null || true
xfconf-query -c xfce4-terminal -p /color-foreground -n -t string -s "#E6E5E0" 2>/dev/null || true
xfconf-query -c xfce4-terminal -p /color-cursor -n -t string -s "#C84B31" 2>/dev/null || true

# 10. Reload xfsettingsd, xfdesktop, xfwm4 theme (replace WM so 72px titlebar applies immediately!), and xfce4-panel
pgrep -x xfsettingsd >/dev/null 2>&1 || xfsettingsd --display=:0 >/dev/null 2>&1 &
pkill xfdesktop 2>/dev/null || true
pkill xfce4-terminal 2>/dev/null || true
sleep 0.6
xfwm4 --replace --display=:0 >/dev/null 2>&1 &
xfdesktop --display=:0 >/dev/null 2>&1 &
xfce4-panel >/dev/null 2>&1 &
sleep 1.2
xfdesktop --reload >/dev/null 2>&1 || true
show_welcome_once

# Unified OLED Wi-Fi & BT tray icons are rendered natively by hw_buttons.py
pkill -x nm-applet 2>/dev/null || true
pkill -x blueman-applet 2>/dev/null || true
pkill -x blueman-tray 2>/dev/null || true

if [ -x /usr/lib/xfce4/notifyd/xfce4-notifyd ] && ! pgrep -x xfce4-notifyd >/dev/null 2>&1; then
    nohup /usr/lib/xfce4/notifyd/xfce4-notifyd >/tmp/notifyd.log 2>&1 &
fi
echo "RICE_INK_OK"
