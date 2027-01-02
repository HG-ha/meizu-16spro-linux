<div align="center">

<h1>Meizu 16s Pro (<code>m1973</code>) Mainline Linux</h1>

<p>
  <strong>追求源于热爱 · 极致源于梦想 · 原生裸机主线 Linux 7.4 移植工程（Qualcomm SM8150-AC）</strong>
</p>

<p>
  <img alt="Kernel" src="https://img.shields.io/badge/Kernel-Mainline%207.4.0-111113?style=for-the-badge&logo=linux&logoColor=ECEBE6" />
  <img alt="Userspace" src="https://img.shields.io/badge/Userspace-Alpine%203.25.1%20aarch64-18181B?style=for-the-badge&logo=alpinelinux&logoColor=ECEBE6" />
  <img alt="Desktop" src="https://img.shields.io/badge/Desktop-XFCE4%204.20%20%2B%20Ink%20UI-18181B?style=for-the-badge&logo=xfce&logoColor=ECEBE6" />
  <img alt="SoC" src="https://img.shields.io/badge/SoC-SM8150--AC%208--Core-C84B31?style=for-the-badge&logo=qualcomm&logoColor=white" />
  <img alt="License" src="https://img.shields.io/badge/License-GPL--2.0-26262A?style=for-the-badge" />
</p>

<p>
  <a href="#-实机预览">实机预览</a> ·
  <a href="#-特性亮点">特性亮点</a> ·
  <a href="#-硬件适配状态">硬件状态</a> ·
  <a href="#-快速开始">快速开始</a> ·
  <a href="#-文档导航">文档导航</a>
</p>

</div>

---

> [!NOTE]
> 本项目**不是** Termux / proot 容器，而是通过独立 `recovery` 分区（`/dev/sda13`）直接引导的**原生裸机主线 Linux 7.4 内核** + **Alpine Linux 3.25.1 (`aarch64`) 社区包生态**。默认走**免分区零风险模式**（精简 SquashFS 桌面放在未加密 `/dev/sda14` `cache` 分区），**不修改 Android `boot` / `system` / `vendor` / `userdata` 分区**，可脱离电脑直进桌面。

---

## 📱 实机预览

<p align="center">
  <img src="docs/assets/boot-splash.png" alt="Meizu 16s Pro Pure OLED Boot Splash" width="180" />
  &nbsp;&nbsp;
  <img src="docs/assets/desktop.png" alt="Meizu 16s Pro XuanMo Graphite Desktop Live Framebuffer Screenshot" width="180" />
  &nbsp;&nbsp;
  <img src="docs/assets/keyboard.png" alt="WeChat-style Touch Pinyin Keyboard 403 PPI" width="180" />
  &nbsp;&nbsp;
  <img src="docs/assets/linuxboot-app.png" alt="Linux Boot v3.1 Android App" width="180" />
  <br />
  <sub>纯黑 OLED 开机闪屏 · 「玄墨 · 石墨」桌面（<code>403 PPI</code> 缩放） · 微信输入法风格触控拼音键盘（<code>24,000</code> 高频词） · <code>Linux Boot v3.1</code> 安装器（<code>2×2</code> Bento + 进度环）</sub>
</p>

---

## ✨ 特性亮点

| 维度 | 核心能力 |
| :--- | :--- |
| **脱离电脑直进桌面** | `262.30 MiB` `xz` SquashFS 精简桌面（`rootfs.sqfs`）存放在未加密 `/dev/sda14`（`cache`），`tmpfs` overlay 层提供 `2 GB` 可写运行空间、重启洁净如新；也支持独立 `LABEL=m1973-linux` ext4 分区完整持久化 |
| **仪式感开机闪屏** | `initramfs/splash.fb.gz`（仅 `45.9 KB`），`0.03s` 直绘 `1080×2232` 纯黑 AMOLED 闪屏，分段真实进度条（`12→56%` 挂载 → `64→96%` 服务与桌面初始化），在 Xorg 接管 `/dev/fb0` 前干净收尾 |
| **「玄墨 · 石墨」中文移动 UI** | Leica / Braun 极简美学：纯黑 `#000000` 融边、`#ECEBE6` 暖白排版、单点 `#C84B31` 朱砂点缀、16 枚单色 `meizu-ink` SVG、全简体中文 15 项精简 `应用` 菜单（含 `实用工具` / `系统设置` / `高级设置`）、右上角统一 OLED Wi-Fi/蓝牙/电量托盘图标（直达自研设置面板）、GTK3/GTK4（`file-roller`）纯黑适配与 `Thunar` 列表视图 |
| **手机级触控手势** | Goodix GT9886 I2C Doze 解锁（`0x30F0=0xAA`）+ `uinput` 10 指 MT Protocol B：`20px` 点击防抖锚点、**长按 550ms 右键菜单**、**双指轻点右键**、**双指自然滚动**、Thunar 单击打开、`36px / 450ms` 双击容差 |
| **实体按键与真实遥测** | `pm8941_pwrkey` / `resin` / `gpio-keys`（`event0/1/2`）：短按电源纯黑息屏/唤醒、长按/Dock 电源键唤起 2×2 石墨控制面板（含 `pm8150b_adc` **真实电池电压 / USB 充电状态**、27 路温区、触控键盘、重启回 Flyme、关机） |
| **一键安装工具链** | Android 端 `LinuxBoot.apk` v3.1（「玄墨 · 石墨」2×2 Bento 状态卡 + 圆形进度环 + 实时检测 `recovery` 是否被还原 + 自动兼容 Flyme 官方 Root / Magisk + 一键安装/更新/重置/还原）+ PC 端 [install-linux.ps1](tools/install-linux.ps1) |
| **社区生态 & Docker** | Alpine `v3.25.1`（`main` + `community` 28,500+ 包），内核已内建 `OVERLAY_FS` / `SQUASHFS_ZSTD` / `CGROUPS` / `USER_NS` / `NETFILTER` / `BRIDGE` / `VETH` / `SECCOMP` |

---

## 📊 硬件适配状态

| 模块 | 硬件 / 驱动 | 状态 | 说明 |
| :--- | :--- | :---: | :--- |
| CPU / 内存 | SM8150-AC (8 核) / 6 GB LPDDR4X | ✅ | 8/8 在线，`cpuidle.off=1` |
| UFS 存储 | Samsung `KLUDG4UHDB-B2D1` (128 GB) | ✅ | 全部 6 个 LUN（`sda`–`sdf`）识别 |
| 显示 & 开机闪屏 | `msm_drm` + `sofef00m-m1973` (`card1-DSI-1`) | ✅ | `45.9 KB` OLED 闪屏 + 纯 `modesetting` `1080×2232` + `ae94000.dsi.0` 硬件背光/真息屏 + XRandR 四向瞬时旋转 |
| USB 网络 | `a600000.dwc3` + ConfigFS RNDIS | ✅ | `172.16.42.1` (`<1ms`)，始终保留救援 Shell |
| 触控 & 手势 | Goodix GT9886 (`i2c17` @ `0x5d`) | ✅ | 10 指 MT + 防抖 + 长按右键 + 双指滚动 |
| 实体按键 | `pm8941_pwrkey` / `resin` / `gpio-keys` | ✅ | 短按息屏 / 长按菜单 / 音量 HUD / 组合键键盘 |
| 电池电压 / 充电 | `pm8150b_adc` (`vbat_sns`, `usb_in`) | ✅ | 实测 `4.23V` / `4.49V` USB 输入实时显示 |
| 温度监控 | `qcom-spmi-temp-alarm` + TSENS | ✅ | 27 路 SoC / PMIC 实时温区 |
| 免分区直进桌面 | `/dev/sda14` (`cache`) SquashFS + overlay | ✅ | `262.30 MiB` `xz`（SHA-256 `559856cf...`），余 `201.5 MiB`，脱离电脑直进 |
| `rmtfs` / MPSS | `rmtfs_mem@9fa00000` + `modem.mdt` | ✅ | `/dev/qcom_rmtfs_mem1` 就绪，`remoteproc0` 开机自动拉起 |
| Wi-Fi | `WCN3998` (`ath10k_snoc` + `bdwlan.bin`) | ✅ | 2.4 / 5 GHz VHT80（实测 **`585 MBit/s`、`0%` 丢包、HTTPS `200` `0.074s`**）；通过 [0001-ath10k-wcn3990-precreate-bss-peer.patch](patches/0001-ath10k-wcn3990-precreate-bss-peer.patch) 在 STA `vdev_start` 前预建并复用 `WMI_PEER_TYPE_BSS` peer，含 `LC_ALL=C` 顶栏三弧图标与自动 NTP 对时 |
| 蓝牙 | `qcom,wcn3998-bt` (`uart13`, `hci0`) | ✅ | 原生加载 `crbtfw21.tlv`/`crnv21.bin`，BT 5.0（`Version: 0x09`）+ 稳定 LAA MAC（`8A:C1:BD:3A:32:18`）+ PMU 上电竞态自动重绑重试 + 自研 `bt_settings.sh` |
| GPU / 音频 / 传感 / 快充 | Adreno 640 / Venus / `CS35L41` / `SLPI` / `AW8697` | ⏳ | 规划中（见 [docs/ROADMAP.md](docs/ROADMAP.md)） |

---

## 🚀 快速开始

> [!IMPORTANT]
> 本项目仅适用于**已完成 Bootloader 解锁**的设备，**不提供**任何非授权解 BL 或漏洞破解工具。

1. **已解锁 + 已 Root（脱离电脑）**：安装 `LinuxBoot.apk` v2.1 → 按顺序点击「安装内核」→「部署桌面镜像到 cache」→「启用 Flyme 防还原保护」→「一键重启进入 Linux」。
2. **已解锁、无 Root（电脑一次刷入）**：进入 Fastboot（`音量下 + 电源`），运行 `tools/install-linux.ps1`；之后按住 **`音量+` 不放 + 电源键** 启动原生 Linux。
3. **远程调试**：USB 连接后 `telnet 172.16.42.1 23` 或 `ssh root@172.16.42.1`（默认密码 `linux`，登录后请自行修改）。
4. **快速编译**：首次构建缓存镜像 `m1973-builder:24.04` 后，M4 Mac 增量重编内核/设备树/initramfs 仅需 **~4 秒**。

---

## 📚 文档导航

| 文档 | 内容概览 |
| :--- | :--- |
| [docs/HARDWARE.md](docs/HARDWARE.md) | 硬件参数、UFS 分区表、`rmtfs_mem@9fa00000` 与 `pm8150b_adc` 笔记 |
| [docs/BUILD_AND_FLASH.md](docs/BUILD_AND_FLASH.md) | 缓存镜像编译、系统定制与安全刷写步骤 |
| [docs/USAGE.md](docs/USAGE.md) | 触控手势、实体按键、控制面板与排错手册 |
| [docs/ROADMAP.md](docs/ROADMAP.md) | 已验收里程碑及 GPU / 音频 / 传感器 / 独立分区路线图 |

---

## ⚠️ 免责声明

> [!WARNING]
> 刷写手机分区存在风险。本项目默认**仅写入 `recovery`（`/dev/sda13`）和 `cache`（`/dev/sda14/meizu-linux/`）**，所有脚本均含头校验 + 体积校验 + SHA-256 回读校验；请勿在未备份的情况下改动 `userdata` / `system` / `vendor`。

## 👤 作者与致谢

- **Maintainer**: **HG-ha** — [HG-ha/meizu-16spro-linux](https://github.com/HG-ha/meizu-16spro-linux)
- 感谢 Linux Mainline、`torvalds/linux`、Alpine Linux 及 Qualcomm SM8150 开源社区。
