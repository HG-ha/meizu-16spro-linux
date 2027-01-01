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
- [x] **免分区持久化直进桌面**：`339.9 MB` `zstd` SquashFS 落盘 `/dev/sda14` (`cache`)，`tmpfs` overlay 2 GB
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
- [ ] 完成 Xorg 纯 `modesetting`（移除旧 `FBDEV(0)` 配置、单独在 `msm` 就绪后启动）+ 瞬时 `xrandr --rotate` 与实机亮度滑块截图验收
- [ ] 修复 `WCN3990` `wlan_process` `WCSS_WLAN1_GDSCR.PWR_ON` 超时 / `CCPM: SRPLL lock failed`（46 个 QMI 服务与 `chip_id 0x30224` 已打通）与 `qrtr-ns` 缺失
- [ ] 修复 `WCN3990` Cherokee 蓝牙 `hci0` `0xfc00 tx timeout`（`wcn3990-pmu` 与 `uart13` 已绑定，需继续排查时钟/流控/冷启动）
- [ ] 实机运行 `dockerd` 容器验证

## Phase 3 — 原生外设完善（规划中 ⏳）
- [ ] 将验证通过的 `msm_drm` + `sofef00m` 切为 `=y`，配合 `modesetting` 实现免重启瞬时 XRandR 旋转
- [ ] 接入 Adreno 640 (`freedreno` Mesa) 与 Venus 视频硬解
- [ ] 音频（双 **Cirrus `CS35L41`** + `AQT1000` + `WSA881x` + `ADSP`）与 `PM8150B` 标准 Fuel Gauge / `SMB1390` 快充
- [ ] 接入 `SLPI` 加速度传感器实现重力自动旋转
- [ ] 线性马达（`AW8697`）、屏下指纹（`QBT1000`/`goodix`）、NFC（`PN544`）、相机/闪光灯与 `cpuidle` 深度休眠
- [ ] 将 `gt9886` 触控迁入主线内核 IRQ 驱动
