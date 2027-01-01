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

## Phase 2 — 无线联网与体验完善（进行中 🚧）
- [x] 迁移 `rmtfs_mem` 到 `0x9fa00000`（`qcom,use-guard-pages`），`/dev/qcom_rmtfs_mem1` 正常就绪
- [x] `udevadm trigger --subsystem-match=block` + `modem.mdt` 成功启动并完成 `ath10k_snoc` QMI 握手（`chip_id 0x30224`）
- [ ] 修复 `WCSS_WLAN1_GDSCR.PWR_ON` 超时与 `CCPM: SRPLL lock failed`（配合 `qrtr-ns` 与电源/时钟核查），点亮 `wlan0`
- [ ] 排查 `WCN3990` Cherokee 蓝牙 `hci0` `0xfc00 tx timeout`
- [ ] 实测 `misc` BCB 或 `kexec` 实现无需按「音量+」的「重启进 Linux」按钮
- [ ] 实机运行 `dockerd` 容器验证
- [ ] 可选：为重度用户提供独立 `LABEL=m1973-linux` ext4 分区完整 Chrome + Docker 持久化脚本

## Phase 3 — 原生显示与外设完善（规划中 ⏳）
- [ ] 接入主线 `panel-samsung-sofef00` DRM 驱动（硬件背光与屏幕旋转）
- [ ] 接入 Adreno 640 (`msm` DRM / `freedreno` Mesa) 硬件加速
- [ ] 音频 (`cs48l32`) 与 `pm8150b` 电量百分比/充电器 `power_supply`
- [ ] 将 `gt9886` 触控迁入主线内核 IRQ 驱动
