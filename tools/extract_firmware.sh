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
mkdir -p "$MODEM_MNT" "$VENDOR_MNT" "$BT_MNT" \
         "$TARGET/lib/firmware/ath10k/WCN3990/hw1.0" \
         "$TARGET/lib/firmware/qcom/sm8150" \
         "$TARGET/lib/firmware/qca"

cleanup() {
    umount "$MODEM_MNT" 2>/dev/null || true
    umount "$VENDOR_MNT" 2>/dev/null || true
    umount "$BT_MNT" 2>/dev/null || true
}
trap cleanup EXIT

if [ -b /dev/sde4 ] && mount -o ro /dev/sde4 "$MODEM_MNT" 2>/dev/null; then
    echo "[fw] mounted /dev/sde4 (modem) ro"
    IMG="$MODEM_MNT/image"
    if [ -f "$IMG/wlanmdsp.mbn" ]; then
        cp -f "$IMG/wlanmdsp.mbn" "$TARGET/lib/firmware/qcom/sm8150/"
        echo "[fw] copied wlanmdsp.mbn"
    fi
    if [ -f "$IMG/bdwlan.bin" ]; then
        cp -f "$IMG/bdwlan.bin" "$TARGET/lib/firmware/ath10k/WCN3990/hw1.0/board.bin" 2>/dev/null || true
        cp -f "$IMG/bdwlan."* "$TARGET/lib/firmware/qcom/sm8150/" 2>/dev/null || true
        echo "[fw] copied bdwlan.*"
    fi
    # Copy MPSS modem firmware if present (needed by remoteproc_mpss / WCN3990 QMI)
    if [ -f "$IMG/modem.mdt" ]; then
        cp -f "$IMG/modem.mdt" "$IMG"/modem.b* "$TARGET/lib/firmware/qcom/sm8150/" 2>/dev/null || true
        [ -f "$IMG/mba.mbn" ] && cp -f "$IMG/mba.mbn" "$TARGET/lib/firmware/qcom/sm8150/" 2>/dev/null || true
        echo "[fw] copied modem.mdt/b*"
    fi
fi

if [ -b /dev/sda20 ] && mount -o ro /dev/sda20 "$VENDOR_MNT" 2>/dev/null; then
    echo "[fw] mounted /dev/sda20 (vendor) ro"
    VF="$VENDOR_MNT/firmware"
    for f in a640_gmu.bin a640_zap.mdt a640_zap.b00 a640_zap.b01 a640_zap.b02 a640_zap.elf ipa_fws.mdt ipa_fws.b00 ipa_fws.b01 ipa_fws.b02 ipa_fws.b03 ipa_fws.b04; do
        [ -f "$VF/$f" ] && cp -f "$VF/$f" "$TARGET/lib/firmware/qcom/" 2>/dev/null || true
    done
    echo "[fw] copied GPU/IPA firmware metadata"
fi

# WCN3998 Bluetooth 5.0 firmware: under qcom,wcn3990-bt binding the kernel computes
# rom_ver=0x01 for SOC 0x40010224 and requests qca/crbtfw01.tlv + qca/crnv01.bin.
# Prefer read-only stock bluetooth partition (/dev/sde5), fall back to Alpine linux-firmware-qca .zst.
BT_DEV=""
for cand in /dev/disk/by-partlabel/bluetooth /dev/sde5; do
    [ -b "$cand" ] && BT_DEV="$cand" && break
done
if [ -n "$BT_DEV" ] && mount -o ro "$BT_DEV" "$BT_MNT" 2>/dev/null; then
    echo "[fw] mounted $BT_DEV (bluetooth) ro"
    BI="$BT_MNT/image"
    if [ -f "$BI/crbtfw21.tlv" ] && [ -f "$BI/crnv21.bin" ]; then
        cp -f "$BI/crbtfw21.tlv" "$TARGET/lib/firmware/qca/crbtfw01.tlv"
        cp -f "$BI/crnv21.bin" "$TARGET/lib/firmware/qca/crnv01.bin"
        echo "[fw] extracted crbtfw21.tlv/crnv21.bin -> qca/crbtfw01.tlv & crnv01.bin"
    fi
fi
if [ ! -s "$TARGET/lib/firmware/qca/crbtfw01.tlv" ] && [ -f "$TARGET/lib/firmware/qca/crbtfw21.tlv.zst" ] && command -v zstd >/dev/null 2>&1; then
    zstd -dfq "$TARGET/lib/firmware/qca/crbtfw21.tlv.zst" -o "$TARGET/lib/firmware/qca/crbtfw01.tlv" 2>/dev/null || true
fi
if [ ! -s "$TARGET/lib/firmware/qca/crnv01.bin" ] && [ -f "$TARGET/lib/firmware/qca/crnv21.bin.zst" ] && command -v zstd >/dev/null 2>&1; then
    zstd -dfq "$TARGET/lib/firmware/qca/crnv21.bin.zst" -o "$TARGET/lib/firmware/qca/crnv01.bin" 2>/dev/null || true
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
