#!/bin/sh
# Read-only extraction of real Meizu 16s Pro (m1973) firmware from stock partitions
# into rootfs /lib/firmware (never writes to /dev/sde4 or /dev/sda20).
set -e

TARGET="${1:-/}"
START_RPROC=1
[ "${2:-}" = "--no-start-rproc" ] && START_RPROC=0
MODEM_MNT=/tmp/m1973_modem_ro
VENDOR_MNT=/tmp/m1973_vendor_ro
BT_MNT=/tmp/m1973_bt_ro
DSP_MNT=/tmp/m1973_dsp_ro
mkdir -p "$MODEM_MNT" "$VENDOR_MNT" "$BT_MNT" "$DSP_MNT" \
         "$TARGET/lib/firmware/ath10k/WCN3990/hw1.0" \
         "$TARGET/lib/firmware/qcom/sm8150" \
         "$TARGET/lib/firmware/qca"

cleanup() {
    umount "$MODEM_MNT" 2>/dev/null || true
    umount "$VENDOR_MNT" 2>/dev/null || true
    umount "$BT_MNT" 2>/dev/null || true
    umount "$DSP_MNT" 2>/dev/null || true
}
trap cleanup EXIT

find_part() {
    for cand in "$@"; do
        if [ -b "$cand" ]; then
            printf '%s' "$cand"
            return 0
        fi
    done
    return 1
}

copy_rproc_fw() {
    src_dir="$1"
    dst_dir="$2"
    [ -d "$src_dir" ] || return 0
    for prefix in adsp cdsp slpi; do
        for f in "$src_dir/$prefix.mdt" "$src_dir/$prefix".b* "$src_dir/$prefix".jsn; do
            [ -f "$f" ] && cp -f "$f" "$dst_dir/" 2>/dev/null || true
        done
    done
    for f in "$src_dir/venus.mdt" "$src_dir"/venus.b*; do
        [ -f "$f" ] && cp -f "$f" "$dst_dir/" 2>/dev/null || true
    done
}

MODEM_DEV=$(find_part /dev/disk/by-partlabel/modem /dev/sde4 || true)
if [ -n "$MODEM_DEV" ] && mount -o ro "$MODEM_DEV" "$MODEM_MNT" 2>/dev/null; then
    echo "[fw] mounted $MODEM_DEV (modem) ro"
    IMG="$MODEM_MNT/image"
    if [ -f "$IMG/wlanmdsp.mbn" ]; then
        cp -f "$IMG/wlanmdsp.mbn" "$TARGET/lib/firmware/qcom/sm8150/"
        echo "[fw] copied wlanmdsp.mbn"
    fi
    if [ -f "$IMG/bdwlan.bin" ]; then
        # Confirmed from live Flyme dmesg: Board ID=0xff falls back to bdwlan.bin
        # (Board ver: 11 -> byte 12 = 0x11).
        BDF_SRC="bdwlan.bin"
        cp -f "$IMG/$BDF_SRC" "$TARGET/lib/firmware/ath10k/WCN3990/hw1.0/board.bin" 2>/dev/null || true
        cp -f "$IMG/bdwlan."* "$TARGET/lib/firmware/qcom/sm8150/" 2>/dev/null || true
        # CRITICAL on m1973 (WCN3998, qmi-chip-id=0x30224, board-id=0xff):
        # Upstream board-2.bin.zst has a generic 'bus=snoc,qmi-board-id=ff' entry for WCN3990
        # that crashes wlan_process (WCSS_WLAN1_GDSCR.PWR_ON / CCPM SRPLL lock failed).
        # Removing board-2.bin* forces ath10k_snoc to load real stock bdwlan.bin!
        rm -f "$TARGET/lib/firmware/ath10k/WCN3990/hw1.0/board-2.bin" \
              "$TARGET/lib/firmware/ath10k/WCN3990/hw1.0/board-2.bin.zst"
        echo "[fw] copied stock $BDF_SRC -> board.bin (removed incompatible board-2.bin*)"
    fi
    # Copy MPSS modem firmware if present (needed by remoteproc_mpss / WCN3990 QMI)
    if [ -f "$IMG/modem.mdt" ]; then
        cp -f "$IMG/modem.mdt" "$IMG"/modem.b* "$TARGET/lib/firmware/qcom/sm8150/" 2>/dev/null || true
        [ -f "$IMG/mba.mbn" ] && cp -f "$IMG/mba.mbn" "$TARGET/lib/firmware/qcom/sm8150/" 2>/dev/null || true
        echo "[fw] copied modem.mdt/b*"
    fi
    copy_rproc_fw "$IMG" "$TARGET/lib/firmware/qcom/sm8150"
fi

VENDOR_DEV=$(find_part /dev/disk/by-partlabel/vendor /dev/sda20 || true)
if [ -n "$VENDOR_DEV" ] && mount -o ro "$VENDOR_DEV" "$VENDOR_MNT" 2>/dev/null; then
    echo "[fw] mounted $VENDOR_DEV (vendor) ro"
    VF="$VENDOR_MNT/firmware"
    [ -f "$VF/a640_gmu.bin" ] && cp -f "$VF/a640_gmu.bin" "$TARGET/lib/firmware/qcom/" 2>/dev/null || true
    for f in a640_zap.mdt a640_zap.b00 a640_zap.b01 a640_zap.b02 a640_zap.elf; do
        if [ -f "$VF/$f" ]; then
            cp -f "$VF/$f" "$TARGET/lib/firmware/qcom/" 2>/dev/null || true
            cp -f "$VF/$f" "$TARGET/lib/firmware/qcom/sm8150/" 2>/dev/null || true
        fi
    done
    for f in ipa_fws.mdt ipa_fws.b00 ipa_fws.b01 ipa_fws.b02 ipa_fws.b03 ipa_fws.b04; do
        [ -f "$VF/$f" ] && cp -f "$VF/$f" "$TARGET/lib/firmware/qcom/" 2>/dev/null || true
    done
    copy_rproc_fw "$VF" "$TARGET/lib/firmware/qcom/sm8150"
    echo "[fw] copied GPU/IPA/DSP firmware metadata"
fi

# WCN3998 Bluetooth 5.0 firmware: native qcom,wcn3998-bt requests qca/crbtfw21.tlv + qca/crnv21.bin
# (keep Alpine linux-firmware-qca .zst files intact as fallback; prefer read-only /dev/sde5).
BT_DEV=$(find_part /dev/disk/by-partlabel/bluetooth /dev/sde5 || true)
if [ -n "$BT_DEV" ] && mount -o ro "$BT_DEV" "$BT_MNT" 2>/dev/null; then
    echo "[fw] mounted $BT_DEV (bluetooth) ro"
    BI="$BT_MNT/image"
    if [ -f "$BI/crbtfw21.tlv" ] && [ -f "$BI/crnv21.bin" ]; then
        cp -f "$BI/crbtfw21.tlv" "$TARGET/lib/firmware/qca/crbtfw21.tlv"
        cp -f "$BI/crnv21.bin" "$TARGET/lib/firmware/qca/crnv21.bin"
        echo "[fw] extracted native qca/crbtfw21.tlv & qca/crnv21.bin"
    fi
fi

DSP_DEV=$(find_part /dev/disk/by-partlabel/dsp /dev/sde9 || true)
if [ -n "$DSP_DEV" ] && mount -o ro "$DSP_DEV" "$DSP_MNT" 2>/dev/null; then
    echo "[fw] mounted $DSP_DEV (dsp) ro"
    copy_rproc_fw "$DSP_MNT" "$TARGET/lib/firmware/qcom/sm8150"
    copy_rproc_fw "$DSP_MNT/image" "$TARGET/lib/firmware/qcom/sm8150"
    echo "[fw] checked DSP firmware (adsp/cdsp/slpi/venus)"
fi

# Re-bind Wi-Fi & start remoteproc_mpss (modem) only when explicitly requested (START_RPROC=1)
if [ "$START_RPROC" = "1" ]; then
    if [ -d /sys/bus/platform/drivers/ath10k_snoc ] && [ -d /sys/bus/platform/devices/18800000.wifi ]; then
        [ -e /sys/bus/platform/devices/18800000.wifi/driver ] || \
            echo "18800000.wifi" > /sys/bus/platform/drivers/ath10k_snoc/bind 2>/dev/null || true
    fi
    for rp in /sys/class/remoteproc/remoteproc*; do
        [ -r "$rp/name" ] || continue
        nm=$(cat "$rp/name" 2>/dev/null || true)
        st=$(cat "$rp/state" 2>/dev/null || true)
        echo "[fw] remoteproc $(basename "$rp"): name=$nm state=$st"
        if [ "$st" = "offline" ] && echo "$nm" | grep -qiE "modem|mpss|4080000"; then
            echo start > "$rp/state" 2>/dev/null || echo "[fw] remoteproc start failed (check dmesg)"
        fi
    done
fi
echo "[fw] done"
