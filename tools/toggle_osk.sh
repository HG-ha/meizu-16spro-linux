#!/bin/sh
# Instant toggle for the WeChat-Keyboard-style OLED Touch Pinyin Keyboard (m1973_kbd.py)
# Falls back to Onboard only if m1973_kbd.py is not installed.
export DISPLAY=:0
export HOME=/root
export XDG_RUNTIME_DIR=/tmp/runtime-root
export LANG="${LANG:-zh_CN.UTF-8}"
export LC_ALL="${LC_ALL:-zh_CN.UTF-8}"
export LANGUAGE="${LANGUAGE:-zh_CN:zh}"
mkdir -p "$XDG_RUNTIME_DIR"
chmod 700 "$XDG_RUNTIME_DIR"

# Close legacy Onboard if still running
pkill -x onboard 2>/dev/null || true

if [ -x /usr/local/bin/m1973_kbd.py ]; then
    if pgrep -f '/usr/local/bin/m1973_kbd.py' >/dev/null 2>&1; then
        pkill -USR1 -f '/usr/local/bin/m1973_kbd.py' 2>/dev/null && exit 0
    fi
    nohup python3 /usr/local/bin/m1973_kbd.py >/tmp/kbd.log 2>&1 &
    exit 0
fi

# Fallback: legacy Onboard
if pidof onboard >/dev/null 2>&1; then
    pkill -x onboard 2>/dev/null || true
    exit 0
fi
nohup onboard --size=1024x520 -x 28 -y 1576 >/tmp/onboard.log 2>&1 &
