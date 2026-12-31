#!/bin/sh
# Toggle Onboard touch on-screen keyboard on Meizu 16s Pro (1080x2232)
export DISPLAY=:0
export HOME=/root
export XDG_RUNTIME_DIR=/tmp/runtime-root
export LANG="${LANG:-zh_CN.UTF-8}"
export LC_ALL="${LC_ALL:-zh_CN.UTF-8}"
export LANGUAGE="${LANGUAGE:-zh_CN:zh}"
mkdir -p "$XDG_RUNTIME_DIR"
chmod 700 "$XDG_RUNTIME_DIR"

if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ]; then
    XPID=$(pidof xfce4-session 2>/dev/null | awk '{print $1}')
    if [ -n "$XPID" ] && [ -r "/proc/$XPID/environ" ]; then
        BUS=$(tr '\0' '\n' < "/proc/$XPID/environ" | grep '^DBUS_SESSION_BUS_ADDRESS=' | head -n1 | cut -d= -f2-)
        [ -n "$BUS" ] && export DBUS_SESSION_BUS_ADDRESS="$BUS"
    fi
fi

# Prefer D-Bus ToggleVisible when onboard is already running
if pidof onboard >/dev/null 2>&1 || pgrep -f '/usr/bin/onboard' >/dev/null 2>&1; then
    if command -v dbus-send >/dev/null 2>&1 && [ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ]; then
        dbus-send --session --type=method_call \
            --dest=org.onboard.Onboard /org/onboard/Onboard/Keyboard \
            org.onboard.Onboard.Keyboard.ToggleVisible 2>/dev/null && exit 0
    fi
    pkill -f '/usr/bin/onboard' 2>/dev/null || true
    exit 0
fi

# First launch: OLED-friendly dark theme, compact layout (Ctrl/Alt/Esc/Tab/Arrows)
# Geometry: x=28..1052, y=1554..2094 -> sits cleanly above bottom dock (y=2110) & rounded corners!
LAYOUT="${ONBOARD_LAYOUT:-/usr/share/onboard/layouts/Compact.onboard}"
THEME="${ONBOARD_THEME:-/usr/share/onboard/themes/Nightshade.theme}"
[ -f "$LAYOUT" ] || LAYOUT="/usr/share/onboard/layouts/Small.onboard"
[ -f "$THEME" ] || THEME="/usr/share/onboard/themes/DarkRoom.theme"

if command -v gsettings >/dev/null 2>&1; then
    gsettings set org.onboard.window.landscape dock-expand false 2>/dev/null || true
    gsettings set org.onboard.window docking-enabled false 2>/dev/null || true
    gsettings set org.onboard.window force-to-top true 2>/dev/null || true
    gsettings set org.onboard.window window-decoration false 2>/dev/null || true
    gsettings set org.onboard.window background-transparency 0.0 2>/dev/null || true
fi

EXTRA=""
[ -f "$LAYOUT" ] && EXTRA="$EXTRA -l $LAYOUT"
[ -f "$THEME" ] && EXTRA="$EXTRA -t $THEME"

nohup onboard --size=1024x540 -x 28 -y 1554 $EXTRA >/tmp/onboard.log 2>&1 &
