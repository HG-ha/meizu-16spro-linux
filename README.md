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
  <sub>纯黑 OLED 开机闪屏 · 「玄墨 · 石墨」干净桌面（仅首启弹一次终端） · 微信输入法风格触控键盘（默认英文 / <code>24,000</code> 高频词） · <code>Linux Boot v3.1</code> 安装器</sub>
</p>

---

## ✨ 特性亮点

| 维度 | 核心能力 |
| :--- | :--- |
| **脱离电脑直进桌面** | `306.31 MiB` `xz` SquashFS 桌面（`rootfs.sqfs`）存放在未加密 `/dev/sda14`（`cache`），`tmpfs` overlay 提供 `2 GB` 可写空间；内置 `m1973-persist-save` 持久化 SSH 密钥、Wi-Fi、蓝牙配对、旋转、音量与首启标记 |
| **仪式感开机闪屏** | `initramfs/splash.fb.gz`（仅 `45.9 KB`），`0.03s` 直绘 `1080×2232` 纯黑 AMOLED 闪屏，分段真实进度条（`12→56%` 挂载 → `64→96%` 服务与桌面初始化），在 Xorg 接管 `/dev/fb0` 前干净收尾 |
| **「玄墨 · 石墨」中文移动 UI** | Leica / Braun 极简美学：纯黑 `#000000` 融边、`#ECEBE6` 暖白排版、单点 `#C84B31` 朱砂点缀、16 枚单色 `meizu-ink` SVG、全简体中文 15 项精简 `应用` 菜单（含 `实用工具` / `系统设置` / `高级设置`）、右上角统一 OLED Wi-Fi/蓝牙/电量托盘图标（直达自研设置面板）、GTK3/GTK4（`file-roller`）纯黑适配与 `Thunar` 列表视图 |
| **手机级触控手势** | Goodix GT9886 I2C Doze 解锁（`0x30F0=0xAA`）+ `uinput` 10 指 MT Protocol B：`20px` 点击防抖锚点、**长按 550ms 右键菜单**、**双指轻点右键**、**双指自然滚动**、Thunar 单击打开、`36px / 450ms` 双击容差 |
| **实体按键与真实遥测** | `pm8941_pwrkey` / `resin` / `gpio-keys`（`event0/1/2`）：短按电源纯黑息屏/唤醒、长按/Dock 电源键唤起 2×2 石墨控制面板（含 `pm8150b_adc` **真实电池电压 / USB 充电状态**、27 路温区、触控键盘、重启回 Flyme、关机） |
| **一键安装工具链** | Android 端 `LinuxBoot.apk` v3.1（「玄墨 · 石墨」2×2 Bento 状态卡 + 圆形进度环 + 实时检测 `recovery` 是否被还原 + 自动兼容 Flyme 官方 Root / Magisk + 一键安装/更新/重置/还原）+ PC 端 [install-linux.ps1](tools/install-linux.ps1) |
| **社区生态 & Docker** | Alpine `v3.25.1`（`main` + `community` 28,500+ 包），已内置 **`dockerd 29.10.2` / `containerd` / `runc`**（自动挂载 `cgroup2`，`--storage-driver=vfs`），并齐备 `exfatprogs`、`ntfs-3g`、`dosfstools`、`e2fsprogs`、`usbutils`、`udisks2`、`gvfs` |

---

## 📊 硬件适配状态

| 模块 | 硬件 / 驱动 | 状态 | 说明 |
| :--- | :--- | :---: | :--- |
| CPU / 内存 | SM8150-AC (8 核) / 6 GB LPDDR4X | ✅ | 8/8 在线，`cpuidle.off=1` |
| UFS 存储 | Samsung `KLUDG4UHDB-B2D1` (128 GB) | ✅ | 全部 6 个 LUN（`sda`–`sdf`）识别 |
| 显示 & 开机闪屏 | `msm_drm` + `sofef00m-m1973` (`card1-DSI-1`) | ✅ | `45.9 KB` OLED 闪屏 + 纯 `modesetting` `1080×2232` + `ae94000.dsi.0` 硬件背光/真息屏 + XRandR 四向瞬时旋转 |
| USB / Type-C OTG | `a600000.dwc3` + `pm8150b_typec` + `pm8150b_vbus` | ✅ | **USB 2.0 双角色 OTG**（`port_type=[dual]`、`pd-disable`、`1.5A` VBUS、`usb_role` 自动切换）+ `exFAT`/`NTFS3`/`UAS`/`HIDDEV`/`snd-usb-audio`/`uvcvideo`/`r8152`/`udisks2` + 保留 `172.16.42.1` RNDIS |
| 触控 & 键盘 | Goodix GT9886 (`i2c17` @ `0x5d`) + `m1973_kbd.py` | ✅ | 10 指 MT + 防抖 + 长按右键 + 双指滚动；触控键盘**默认英文**（可一键切中文拼音），旋转防抖自适应 |
| 实体按键 | `pm8941_pwrkey` / `resin` / `gpio-keys` | ✅ | 短按息屏 / 长按菜单 / 音量 HUD / 组合键键盘 |
| 电池电压 / 充电 | `pm8150b_adc` (`vbat_sns`, `usb_in`) | ✅ | 实时电压估算 %（已过滤外设电池避免抢占） |
| 温度监控 | `qcom-spmi-temp-alarm` + TSENS | ✅ | 27 路 SoC / PMIC 实时温区 |
| 免分区直进桌面 | `/dev/sda14` (`cache`) SquashFS + `persist/` | ✅ | `306.31 MiB` `xz`（SHA-256 `b2f9a908...`），余 `~157 MiB`；冷启动自动恢复 Wi-Fi / 蓝牙 / SSH / 旋转 / 音量与首启标记 |
| `rmtfs` / MPSS | `rmtfs_mem@9fa00000` + `modem.mdt` | ✅ | `/dev/qcom_rmtfs_mem1` 就绪，`remoteproc0` 开机自动拉起 |
| Wi-Fi | `WCN3998` (`ath10k_snoc` + `bdwlan.bin`) | ✅ | 2.4 / 5 GHz VHT80（`585 MBit/s`、`0%` 丢包、HTTPS `200`）；持久化冷启动自动重连 + 全天候自动 NTP 对时 |
| 蓝牙 & 音频 | `qcom,wcn3998-bt` + `PipeWire` + `libspa-bluez5` | ✅ | **BT 5.0 + `CONFIG_BT_LE=y` + `CONFIG_UHID=y`（支持 BLE 键鼠/HOGP）**；`org.bluez.Agent1` 配对代理 + `WirePlumber` / `wpctl` 蓝牙 A2DP & USB 音频切换 |
| GPU 硬件加速 | Adreno 640 (`msm_drm` + `GMU v2.0.261`) | ✅ | `/dev/dri/renderD128` 就绪（`a630_sqe.fw` + `a640_gmu.bin` + 原厂签名 `a640_zap.mdt`）；实测 **`freedreno FD640` `OpenGL ES 3.2 Mesa 26.3.2`** + `libvulkan_freedreno.so` |
| Docker | `dockerd 29.10.2` + `containerd` + `runc` | ✅ | 自动挂载 `cgroup2`（`--storage-driver=vfs` 初始化通过；持久化镜像建议配独立 `m1973-linux` 分区） |
| 内置扬声器 / 传感 / 其他 | `CS48L32`+`CS35L41` / `Venus` / `SLPI` / `AW8697` / `FG` | ⏳ | 上游 `v7.4` 暂无 `sm8150` 绑定（`SND_SOC_CS35L41_SPI` 模块已编好待用）；详见 [docs/ROADMAP.md](docs/ROADMAP.md) |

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
