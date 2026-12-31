<div align="center">

<h1>Meizu 16s Pro (<code>m1973</code>) Mainline Linux</h1>

<p>
  <strong>原生裸机主线 Linux 7.4 移植工程 · 魅族 16s Pro (Qualcomm SM8150-AC / SDM855+)</strong>
</p>

<p>
  <img alt="Kernel" src="https://img.shields.io/badge/Kernel-Mainline%207.4.0-10B981?style=for-the-badge&logo=linux&logoColor=white" />
  <img alt="Userspace" src="https://img.shields.io/badge/Userspace-Alpine%203.25.1%20aarch64-0EA5E9?style=for-the-badge&logo=alpinelinux&logoColor=white" />
  <img alt="Desktop" src="https://img.shields.io/badge/Desktop-XFCE4%204.20%20%2B%20Onboard-6366F1?style=for-the-badge&logo=xfce&logoColor=white" />
  <img alt="SoC" src="https://img.shields.io/badge/SoC-SM8150--AC%208--Core-8B5CF6?style=for-the-badge&logo=qualcomm&logoColor=white" />
  <img alt="License" src="https://img.shields.io/badge/License-GPL--2.0-334155?style=for-the-badge" />
</p>

<p>
  <a href="#-实机桌面预览">桌面预览</a> ·
  <a href="#-特性亮点">特性亮点</a> ·
  <a href="#-硬件适配状态">硬件状态</a> ·
  <a href="#-目录结构">目录结构</a> ·
  <a href="#-快速开始">快速开始</a> ·
  <a href="#-文档导航">文档导航</a>
</p>

</div>

---

> [!NOTE]
> 本项目**不是** Termux / proot 容器，而是通过独立 `recovery` 分区（`/dev/sda13`）直接引导的**原生裸机主线 Linux 7.4 内核** + **Alpine Linux 3.25.1 (`aarch64`) 社区包生态**，默认**不修改 Android `boot` / `system` / `vendor` / `userdata` 分区**，可随时重启回 Flyme。

---

## 📱 实机桌面预览

<p align="center">
  <img src="docs/assets/desktop.png" alt="Meizu 16s Pro Mainline Linux 7.4 Live Framebuffer Screenshot" width="320" />
  <br />
  <sub>直接抓取自真机 <code>/dev/fb0</code>（1080×2232 · 无合成器 OLED 纯黑融边 · <code>Meizu-OLED-Dark</code> · 简体中文 <code>fastfetch</code> 铭牌）</sub>
</p>

---

## ✨ 特性亮点

| 维度 | 核心能力 |
| :--- | :--- |
| **真正裸机主线内核** | 基于上游 `torvalds/linux` **`v7.4`**，8/8 CPU 核心在线，~5.3 GiB 可用 LPDDR4X 内存，完整原生 `root` 权限 |
| **社区生态 & Docker 就绪** | Alpine Linux `v3.25.1`（`main` + `community` 28,500+ 社区包），内核已内建 `OVERLAY_FS` / `CGROUPS` / `USER_NS` / `NETFILTER` / `BRIDGE` / `VETH` / `SECCOMP` |
| **真机 10 指多点触控** | 针对 Goodix GT9886 (Normandy) 逆向修复 I2C Doze 休眠机制（`0x30F0=0xAA`），通过 `ioctl(I2C_RDWR)` + Linux `uinput` MT Protocol B 接入 `libinput` / Xorg |
| **实体按键 & 触控键盘** | 内建 `qcom-pon` + `pm8941-pwrkey` / `resin` + `gpio-keys`（音量加），配 OLED 电源菜单（含 `POPUP` 全屏纯黑息屏）、音量 HUD 与 **Onboard** 暗色触控键盘（Dock 一键唤起或 `音量+` & `音量-` 组合键） |
| **内置 Chromium 159** | 预装 Alpine `v3.25` 最新 ARM64 **`chromium-159`** + `chromium-lang` 中文语言包，封装 `/usr/local/bin/chrome` 适配裸机 root 与 `simple-fb`，直绑底部 Dock 浏览器图标 |
| **OLED 极光中文桌面** | 默认简体中文 (`zh_CN.UTF-8` + `Noto Sans CJK SC` 灰度防彩边渲染)，针对 `1080×2232` 异形圆角 AMOLED 定制 `144 DPI` 安全区、自研 `Meizu-OLED-Dark` 暗色窗口主题、纯黑融边极光壁纸、无合成器零毛边药丸顶栏/常驻 Dock 与竖屏 `fastfetch` 铭牌 |
| **零风险双启动** | 仅占用 `recovery`（`/dev/sda13`），USB RNDIS 网卡自动枚举（`172.16.42.1`），支持 SHA-256 校验自刷写内核 |

---

## 📊 硬件适配状态

| 模块 | 硬件 / 驱动 | 状态 | 说明 |
| :--- | :--- | :---: | :--- |
| CPU / 内存 | SM8150-AC (8 核) / 6 GB LPDDR4X | ✅ | 8/8 在线，`cpuidle.off=1` 规避 RCU stall |
| UFS 存储 | Samsung `KLUDG4UHDB-B2D1` (128 GB) | ✅ | 6 个 LUN（`sda`..`sdf`）全部识别 |
| 显示输出 | `simple-framebuffer` (`1080×2232`) | ✅ | `/dev/fb0` + `/dev/dri/card0`，Xorg/XFCE4 可用 |
| USB 网络 | `a600000.dwc3` + ConfigFS RNDIS | ✅ | Windows 自动识别，`172.16.42.1` (`<1ms`) |
| 触控屏 | Goodix GT9886 (`i2c17` @ `0x5d`) | ✅ | 10 指 MT Protocol B（`tools/gt9886_touch.py`） |
| 触控键盘 | Onboard (`Compact` + `Nightshade`) | ✅ | Dock 按钮 / `音量+` & `音量-` 组合键 |
| 实体按键 | `pm8941_pwrkey` / `resin` / `gpio-keys` | ✅ | `event0/1/2` 已实机注册并驱动 OLED 菜单 / 音量 HUD |
| 浏览器 | Chromium `159` (`chromium-lang`) | ✅ | Dock 浏览器图标直启 `/usr/local/bin/chrome` |
| Wi-Fi | Qualcomm WCN3990 (`ath10k_snoc`) | 🚧 | 驱动已内建，待提取 `/dev/sde4` 固件联调 |
| GPU / 原生 DRM | Adreno 640 / `panel-samsung-sofef00` | ⏳ | 规划中（目前使用 `simple-fb`） |
| 音频 / 充电 / 蓝牙 | `cs48l32` / PM8150B / Cherokee | ⏳ | 规划中 |
| 持久化 Rootfs | 独立分区 / `cache` 精简桌面 | ⏳ | 当前运行于 2 GB `tmpfs`（重启还原） |

---

## 📁 目录结构

```text
meizu-16spro-linux/
├── build-mac.sh                 # M4 Mac ARM64 Docker 原生快速编译脚本 (~40s 增量)
├── build-rootfs.sh              # Alpine 3.25.1 ARM64 GUI rootfs 构建与品牌注入脚本
├── config/
│   └── m1973.config             # Linux 7.4 内核配置片段（Docker/UFS/RNDIS/PON/I2C/Wi-Fi）
├── dts/
│   └── sm8150-meizu-m1973.dts   # 从真机提取验证的 SM8150 设备树
├── initramfs/
│   └── init                     # 裸机首阶段 init（USB RNDIS Gadget + Telnet）
├── tools/
│   ├── gt9886_touch.py          # Goodix GT9886 10 指 MT Protocol B 用户态驱动
│   ├── hw_buttons.py            # 实体按键守护进程（OLED 电源菜单 / 音量 HUD / 键盘组合键）
│   ├── toggle_osk.sh            # Onboard 触控键盘开关脚本（适配圆角与底部 Dock 安全区）
│   └── rice_desktop.sh          # OLED Aurora 桌面、Meizu-OLED-Dark 窗口主题、安全区与 fastfetch
├── docs/
│   ├── HARDWARE.md              # 硬件逆向与设备树参考
│   ├── BUILD_AND_FLASH.md       # 编译、系统定制与安全刷写指南
│   ├── USAGE.md                 # 日常使用、键盘按键与排错手册
│   └── ROADMAP.md               # 后续适配路线图
└── .github/workflows/
    └── build-bootimg.yml        # GitHub Actions CI 自动构建工作流
```

---

## 🚀 快速开始

1. **编译内核与 rootfs**：详见 [docs/BUILD_AND_FLASH.md](docs/BUILD_AND_FLASH.md)。
   - 支持通过环境变量自定义系统铭牌：
     ```bash
     OS_AUTHOR="你的昵称" OS_NAME="My Meizu Linux" OS_VERSION="7.4-custom" \
       KBUILD_BUILD_USER="你的昵称" ./build-mac.sh
     ```
2. **进入 Linux（双启动）**：
   - 将生成的 `boot-meizu-m1973-linux.img` 写入 `recovery`（`/dev/sda13`）。
   - 关机或重启时：**先按住「音量+」，再按电源键**，出现企鹅 / 启动日志后松开。
3. **USB 连接 & 启动桌面**：详见 [docs/USAGE.md](docs/USAGE.md)。
   - Telnet：`172.16.42.1:23`（root）
   - SSH：`ssh root@172.16.42.1`（默认密码 `linux`，登录后请自行修改）

---

## 📚 文档导航

| 文档 | 内容概览 |
| :--- | :--- |
| [docs/HARDWARE.md](docs/HARDWARE.md) | 硬件参数、UFS 分区表与设备树逆向笔记 |
| [docs/BUILD_AND_FLASH.md](docs/BUILD_AND_FLASH.md) | 增量编译、自定义品牌铭牌与安全刷写步骤 |
| [docs/USAGE.md](docs/USAGE.md) | 桌面启动、触控键盘、实体按键与常见问题排错 |
| [docs/ROADMAP.md](docs/ROADMAP.md) | Wi-Fi、GPU / DRM 与持久化 Rootfs 开发路线图 |

---

## ⚠️ 免责声明

> [!WARNING]
> 刷写手机分区存在风险。本项目默认**仅操作 `recovery` 分区（`/dev/sda13`）**，并在脚本内使用头校验 + 体积检查 + SHA-256 校验；请勿在未备份的情况下擦写或调整 `userdata` / `system` / `vendor` 等关键分区。

## 👤 作者与致谢

- **Maintainer**: **HG-ha** — [HG-ha/meizu-16spro-linux](https://github.com/HG-ha/meizu-16spro-linux)
- 感谢 Linux Mainline、`torvalds/linux`、Alpine Linux 及 Qualcomm SM8150 开源社区。
