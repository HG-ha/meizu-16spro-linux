#!/usr/bin/env bash
set -euo pipefail

export PATH="/Applications/Docker.app/Contents/Resources/bin:/opt/homebrew/bin:$PATH"
REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$REPO_DIR/out"

docker volume create m1973-linux-src >/dev/null
docker volume create m1973-ccache >/dev/null

BUILDER_IMG="ubuntu:24.04"
SKIP_APT=0
if docker image inspect m1973-builder:24.04 >/dev/null 2>&1; then
  BUILDER_IMG="m1973-builder:24.04"
  SKIP_APT=1
fi

docker run --rm --platform linux/arm64 \
  -e SKIP_APT="$SKIP_APT" \
  -v "$REPO_DIR:/repo" \
  -v m1973-linux-src:/work \
  -v m1973-ccache:/ccache \
  "$BUILDER_IMG" bash -euo pipefail -c '
    export DEBIAN_FRONTEND=noninteractive
    export CCACHE_DIR=/ccache
    if [ "${SKIP_APT:-0}" != "1" ]; then
      echo "[1/5] Installing native ARM64 build tools..."
      apt-get update -qq
      apt-get install -y -qq --no-install-recommends \
        gcc g++ bc bison flex libssl-dev libelf-dev libncurses-dev \
        device-tree-compiler cpio gzip ccache python3 curl git xz-utils make kmod ca-certificates busybox-static >/dev/null
    else
      echo "[1/5] Using cached toolchain image (skipping apt-get)..."
    fi

    echo "[2/5] Fetching/updating upstream torvalds/linux v7.4..."
    if [ ! -d /work/linux-src/.git ]; then
      git clone --depth 1 --branch v7.4 https://github.com/torvalds/linux.git /work/linux-src
    fi

    echo "[3/5] Injecting m1973 patches, DTS and config..."
    if [ -d /repo/patches ]; then
      for p in /repo/patches/*.patch; do
        [ -f "$p" ] || continue
        if git -C /work/linux-src apply --reverse --check "$p" >/dev/null 2>&1; then
          echo "  patch already applied: $(basename "$p")"
        else
          echo "  applying patch: $(basename "$p")"
          git -C /work/linux-src apply "$p"
        fi
      done
    fi
    cp /repo/dts/sm8150-meizu-m1973.dts /work/linux-src/arch/arm64/boot/dts/qcom/sm8150-meizu-m1973.dts
    if ! grep -q "sm8150-meizu-m1973.dtb" /work/linux-src/arch/arm64/boot/dts/qcom/Makefile; then
      echo "dtb-\$(CONFIG_ARCH_QCOM) += sm8150-meizu-m1973.dtb" >> /work/linux-src/arch/arm64/boot/dts/qcom/Makefile
    fi

    if [ ! -f /work/linux-src/.config ] || ! cmp -s /repo/config/m1973.config /work/.last_m1973.config; then
      make -C /work/linux-src defconfig
      /work/linux-src/scripts/kconfig/merge_config.sh -m -O /work/linux-src /work/linux-src/.config /repo/config/m1973.config
      make -C /work/linux-src olddefconfig
      cp /repo/config/m1973.config /work/.last_m1973.config
    fi

    echo "[4/5] Compiling native ARM64 Linux v7.4 (Image.gz, DTB, modules) with $(nproc) cores..."
    ccache -M 8G >/dev/null
    export KBUILD_BUILD_USER="${KBUILD_BUILD_USER:-HG-ha}"
    export KBUILD_BUILD_HOST="${KBUILD_BUILD_HOST:-meizu-16spro}"
    make -C /work/linux-src -j"$(nproc)" CC="ccache gcc" Image.gz modules qcom/sm8150-meizu-m1973.dtb
    rm -rf /repo/out/modules
    make -C /work/linux-src modules_install INSTALL_MOD_PATH=/repo/out/modules INSTALL_MOD_STRIP=1 >/dev/null
    ccache -s | head -n 12

    echo "[5/5] Building initramfs and packing boot-meizu-m1973-linux.img..."
    rm -rf /tmp/initramfs-root
    mkdir -p /tmp/initramfs-root/{bin,sbin,etc,proc,sys,dev,usr/bin,usr/sbin,tmp,run,root,mnt}
    cp /bin/busybox /tmp/initramfs-root/bin/busybox
    chmod +x /tmp/initramfs-root/bin/busybox
    for applet in sh ash ls cat cp mv rm mkdir rmdir ln mount umount mknod chmod chown clear echo grep sed awk tr head tail uname ifconfig ip sleep setsid telnetd dmesg poweroff reboot sync chroot losetup blkid find pidof df dd printf gzip gunzip zcat; do
      ln -sf busybox "/tmp/initramfs-root/bin/${applet}"
    done
    cp /repo/initramfs/init /tmp/initramfs-root/init
    chmod +x /tmp/initramfs-root/init
    if [ -f /repo/initramfs/splash.fb.gz ]; then
      cp /repo/initramfs/splash.fb.gz /tmp/initramfs-root/splash.fb.gz
    fi
    (cd /tmp/initramfs-root && find . -print0 | cpio --null -ov --format=newc 2>/dev/null | gzip -9 > /tmp/initramfs.cpio.gz)

    cat /work/linux-src/arch/arm64/boot/Image.gz \
        /work/linux-src/arch/arm64/boot/dts/qcom/sm8150-meizu-m1973.dtb \
        > /repo/out/Image.gz-dtb
    cp /work/linux-src/arch/arm64/boot/dts/qcom/sm8150-meizu-m1973.dtb /repo/out/

    python3 - <<PY
import hashlib, struct
def pad(data, page=4096):
    r = len(data) % page
    return data if r == 0 else data + b"\x00" * (page - r)
with open("/repo/out/Image.gz-dtb", "rb") as f: kernel = f.read()
with open("/tmp/initramfs.cpio.gz", "rb") as f: ramdisk = f.read()
base, ka, ra, sa, ta, ps, hv = 0, 0x8000, 0x1000000, 0xf00000, 0x100, 4096, 1
cmdline = b"earlycon=msm_geni_serial,0xa90000 console=ttyMSM0,115200n8 console=tty0 fbcon=font:TER16x32 cpuidle.off=1 clk_ignore_unused pd_ignore_unused loglevel=7 init=/init"
sha = hashlib.sha1()
sha.update(kernel); sha.update(struct.pack("<I", len(kernel)))
sha.update(ramdisk); sha.update(struct.pack("<I", len(ramdisk)))
sha.update(b""); sha.update(struct.pack("<I", 0))
hdr = struct.pack("<8s10I16s512s32s1024s", b"ANDROID!", len(kernel), ka, len(ramdisk), ra, 0, sa, ta, ps, hv, 0, b"\x00"*16, cmdline[:512].ljust(512, b"\x00"), sha.digest().ljust(32, b"\x00"), cmdline[512:1536].ljust(1024, b"\x00"))
hdr += struct.pack("<IQI", 0, 0, 1648)
out = pad(hdr, ps) + pad(kernel, ps) + pad(ramdisk, ps)
with open("/repo/out/boot-meizu-m1973-linux.img", "wb") as f: f.write(out)
print(f"DONE: /repo/out/boot-meizu-m1973-linux.img ({len(out)} bytes)")
PY
    ls -lh /repo/out/
  '
