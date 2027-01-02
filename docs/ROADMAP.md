# 开发路线图（Roadmap）

## Phase 1 — 裸机引导、仪式感启动与工业桌面（已完成 ✅）
- [x] 提取真机 DT / `dtbo_4.dts` / 内存与保留区映射
- [x] 启动上游 `torvalds/linux` **`v7.4`**（8/8 CPU、`cpuidle.off=1`）
- [x] 点亮 `simple-framebuffer` (`1080×2232`) 与全部 6 个 UFS LUN
- [x] 纯黑 OLED 开机闪屏（`MEIZU / 16s PRO · 追求源于热爱 · 极致源于梦想`，`45.9 KB`）+ 实时进度条
- [x] USB RNDIS Gadget (`172.16.42.1`) + Telnet / OpenSSH
- [x] Neon「玄墨 · 石墨」Leica/Braun 极简 UI（5 枚自绘单色线性 SVG、无红叉假 VPN、压缩 JPEG 壁纸 `-90%`）
- [x] Goodix GT9886 10 指多点 + `20px` 防抖锚点 + 长按右键 + 双指轻点右键 + 双指自然滚动 + Thunar 单击打开
- [x] 实体按键（短按息屏 / 长按 2×2 面板 / 音量 HUD / 组合键键盘）+ `reboot -f` / `poweroff -f`
- [x] `pm8150b_adc` 真实电池电压 (`vbat_sns`) / USB 输入 (`usb_in_v_div_16`) 与 27 路温度监测
- [x] **免分区持久化直进桌面**：`262.30 MiB` `xz` SquashFS（`m1973-lite.sqfs`）落盘 `/dev/sda14` (`cache`)，`tmpfs` overlay 2 GB
- [x] `LinuxBoot.apk` v2.1（检测/备份/SHA-256 刷入/部署 `cache`/Magisk 防还原/一键重置/一键还原）+ PC `install-linux.ps1`
- [x] M4 Mac 缓存编译镜像 `m1973-builder:24.04`（增量构建 **~4 秒**）

## Phase 2 — 无线联网、真息屏与 Flyme 交互适配（进行中 🚧）
- [x] 迁移 `rmtfs_mem` 到 `0x9fa00000`（`qcom,use-guard-pages`），`/dev/qcom_rmtfs_mem1` 正常就绪
- [x] 403 PPI DPI/字号适配、系统级 `Meizu-OLED-Dark` 深色主题、`~ › ` 极简 Bash 提示符、单指防抖与键盘多删/卡死彻底修复
- [x] 顶部状态栏实时电量 % 与光学对齐 Cairo 电池图标
- [x] Flyme 风格控制中心（硬件亮度滑块/动态硬件息屏与纯黑回退、Wi-Fi、旋转、键盘、分离「重启 Linux」与「重启 Flyme」、关闭当前窗口、关机）
- [x] 极简 OLED 设置套件（自动扫描 Wi-Fi 面板、蓝牙/声音诚实状态入口、显示与旋转面板、关于本机实时硬件矩阵）及隐藏失效应用图标
- [x] 四向横竖屏旋转控制器 `m1973-rotate`、`gt9886_touch.py` 旋转坐标映射与边缘手势（侧滑返回 / 右上角下拉控制中心 / 底部上滑回桌面）、`m1973_kbd.py` `SIGUSR2` 横屏自适应
- [x] 打包 `#19` 内核（`sofef00m-m1973` CMD 模式 AMOLED 补丁 + `wcn3990-pmu` DTS + 全套 `=m` 安全模块化）及 `262.25 MiB` `xz` SquashFS（含 43 个闭包 `.ko` 与 `xrandr`/`xinput`/`xdpyinfo`/`kmod`）
- [x] 在 `#19`（`#16`）上实机 `modprobe` 验证 `msm_drm` + `panel-samsung-sofef00`：**`card1-DSI-1` `1080×2232`、`ae94000.dsi.0` `0..1023` 背光调节、`bl_power=4` / `fb0/blank=4` 真硬件息屏与唤醒均 `rc=0`**
- [x] 实机验收 `重启 Linux`（`SYS_reboot(RESTART2, "recovery")` -> PM8150 PON `mode-recovery = <0x1>`，**8 秒**直回 Linux）
- [x] 实机打通 **`WCN3998` 蓝牙 5.0（`hci0`）**：`crbtfw21.tlv/crnv21.bin` → `qca/crbtfw01.tlv/crnv01.bin`、启动后重绑 `serial0-0` 完成 `QCA setup on UART is completed`、`menu mgmt` 写入基于 `serialno` 派生的稳定 LAA MAC 并实测实时扫描周边 BT/BLE 设备
- [x] 完成 `start_services.sh` / `extract_firmware.sh` / `hw_buttons.py` / `rice_desktop.sh` 自动化集成（`--preseed` 预置 XFCE4 XML + 屏蔽 `nm-applet`/`blueman` 早启 + 自动加载 `msm_drm` + 纯 `modesetting` + `monitorDSI-1` 壁纸 + 直接 `fb0/blank=4/0` 真息屏 + 自动初始化蓝牙 5.0）
- [x] 完成 `rootfs.sqfs` 最终重打包落盘 `/dev/sda14`（`275,046,400` B / `262.30 MiB` `xz` `1 MiB` 块，`201.5 MiB` 可用，SHA-256 `559856cfdf994d9b9af12e677a655a760eeddc6263ff342b1eb7607ec4544658`）及 **`#17` 内核冷重启全链路验收 ✅**（`card1-DSI-1`、`ae94000.dsi.0` 硬件背光与 `fb0/blank=4/0`、`panel-1=96px`/`panel-2=128px`、居中 `932×805` 宽终端、清理 Docker 残留 `/etc/resolv.conf`、键盘默认隐藏、`WCN3998` Wi-Fi 与蓝牙同时就绪）
- [x] 全应用 **简体中文 + 手机触控 + OLED 深色** 改造与实机截图验收 ✅：16 枚 `meizu-ink` 单色线性 SVG、顶层 6 项精简中文 `应用` 菜单（共 15 个移动化入口，`实用工具` 4 项 / `系统设置` 7 项，恢复 `高级设置` 内 22 项中文设置）、`hw_buttons.py` 统一接管右上角 OLED Wi-Fi/蓝牙/电量托盘图标（移除 `nm-applet`/`blueman-tray`）、重写 `bt_settings.sh` / `sound_settings.sh` / `m1973-screenshot.py` 与升级 `wifi_settings.sh`（Cairo 信号弧）、`file-roller` GTK4/libadwaita `GSK_RENDERER=cairo` + `gtk-4.0` 深色适配、`Thunar` `ThunarDetailsView` 单行列表视图、`xfce4-taskmanager` 三列宽屏去截断
- [x] 定位 **`WCN3998` Wi-Fi (`wlan0`)** 扫描与关联状态：移除 `board-2.bin*` 后可稳定扫描 23 个 2.4/5 GHz 热点；冷启动实测 `bdwlan.bin`（`0x66d8`）与 `bdwlan.b55`（`0x4ad0`）在全 phymode 下关联仍返回 `WMI_VDEV_START_RESP_EVENTID status error: -1`
- [x] 修复 **`WCN3998` Wi-Fi (`wlan0`)** 关联与冷启动验收 ✅：定位 `WLAN.HL.3.0-02768` 固件要求在 STA `vdev_start` 前预建 `WMI_PEER_TYPE_BSS` peer（否则返回 `0xffffffff`），提交零调试补丁 `patches/0001-ath10k-wcn3990-precreate-bss-peer.patch` 并切回 Flyme 原厂 `bdwlan.bin`（`0x11`）；冷启动实测 `nmcli` 直连 5 GHz（`585.0 MBit/s VHT-MCS 7 80MHz VHT-NSS 2`）及 2.4 GHz，IPv4/IPv6 双栈、Ping `0%` 丢包、DNS 与 NTP 对时后 HTTPS `200`（`0.074s`）全通；修复 `zh_CN` locale 下 `hw_buttons.py` 与 `m1973-about.py` 英文匹配问题并补入联网自动 NTP 对时
- [x] 优化冷启动 `bt-init` PMU 上电竞态自动重绑重试 ✅（冷启动实测自动恢复并绑定 `8A:C1:BD:3A:32:18 BlueZ 5.88 [default]`）
- [x] 切换 DTS 至上游 **`qcom,wcn3998-pmu` / `qcom,wcn3998-bt`**，`btqca.c` 原生加载 `crbtfw21.tlv` / `crnv21.bin`（去掉 `crbtfw01.tlv` 重命名 hack）
- [x] 实机运行 `dockerd` 容器验证 ✅（挂载 `cgroup2` 后 `dockerd 29.10.2` 初始化通过，`--storage-driver=vfs`）
- [x] 触控键盘默认英文（`m1973_kbd.py`）、首启单次欢迎终端（`/cache/meizu-linux/.welcomed`）与 `m1973-persist-save` 持久化（SSH 密钥、Wi-Fi、蓝牙、旋转、音量）✅
- [x] 全套外设内核升级（`CONFIG_BT_LE=y`、`CONFIG_UHID=y`、`CONFIG_EXFAT_FS=y`、`CONFIG_NTFS3_FS=y`、`CONFIG_USB_UAS=y`、`CONFIG_USB_HIDDEV=y`、`SND_USB_AUDIO`/`CS35L41_SPI`/`BTRFS`/`FUSE`/`CIFS`/`HID_*`/`r8152`/`uvcvideo`、`89` 个模块闭包、`exfatprogs`/`ntfs-3g`/`dosfstools`/`e2fsprogs`/`f2fs-tools`/`fuse3`/`parted`/`usbutils`/`udisks2`/`gvfs`/`m1973-screenshot.py`）✅
- [x] Type-C USB 2.0 双角色 OTG（`pm8150b_typec` + `pm8150b_vbus` 1.5A + `dr_mode="otg"` + `usb-role-switch` + `pd-disable`）实机验证 ✅
- [x] `PipeWire` + `WirePlumber` + `pipewire-pulse` + `pipewire-spa-bluez` 开机自启、`bt_settings.sh` 异步 `org.bluez.Agent1` 配对代理、`sound_settings.sh` 多声卡/蓝牙 A2DP/USB 音频切换、全天候自动 NTP 与 `bt-init` 5 轮退避重试 ✅
- [x] **Adreno 640 硬件 GPU（`freedreno FD640` `OpenGL ES 3.2 Mesa 26.3.2` + `libvulkan_freedreno.so`）** 冷启动实机验证 ✅（`a630_sqe.fw.zst` + `a640_gmu.bin` + 原厂签名 `a640_zap.mdt`）
- [x] 最终镜像 `boot-meizu-m1973-linux.img`（`19e-otg-gpu`，`ff49f257...`）+ `m1973-lite.sqfs`（`306.31 MiB`，`b2f9a908...`）落盘验证 ✅

## Phase 3 — 原生外设完善（规划中 ⏳）
- [ ] 将验证通过的 `msm_drm` + `sofef00m` 切为 `=y`；实机插入物理 U 盘 / 移动硬盘 / BLE 键鼠 / 蓝牙耳机验收热插拔体验
- [ ] 独立持久化 ext4 分区方案支持持久 Docker 镜像与无限软件安装
- [ ] `qcom_q6v5_pas` 为 `sm8150` `adsp`/`cdsp`/`slpi` 启用 `auto_boot = false` 并推进 `CS48L32` + `CS35L41` 内置扬声器、`SLPI` 自动旋转与 `Venus` 适配
- [ ] `PM8150B` 标准 Fuel Gauge / `SMB1390` 快充、`AW8697` 线性马达、`QBT1000`/`goodix` 指纹、`PN544` NFC、相机/闪光灯与 `cpuidle` 深度休眠
- [ ] 将 `gt9886` 触控迁入主线内核 IRQ 驱动
