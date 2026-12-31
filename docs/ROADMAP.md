# 开发路线图（Roadmap）

## Phase 1 — 裸机引导与基础交互（已完成 ✅）
- [x] 提取真机 DT / `dtbo_4.dts` / 内存与保留区映射
- [x] 编译并启动上游 `torvalds/linux` **`v7.4`**（8/8 CPU、`cpuidle.off=1` 消除 RCU stall）
- [x] 点亮 `simple-framebuffer` (`1080×2232`) 与全部 6 个 UFS LUN
- [x] USB RNDIS Gadget 自动枚举（`172.16.42.1`）+ Telnet / OpenSSH
- [x] Alpine Linux `3.25.1` ARM64 GUI (`X.Org` + `XFCE4 4.20` + 社区包)
- [x] Goodix GT9886 触控屏 I2C Doze 解锁与 10 指 MT Protocol B 驱动
- [x] OLED Aurora HiDPI 主题（Neon 设计：`Meizu-OLED-Dark` + 纯黑融边圆角安全区）+ 简体中文 (`zh_CN.UTF-8`) + 自定义系统铭牌 / `fastfetch`
- [x] Onboard 触控键盘 + Dock 开关按钮
- [x] 实体按键内核支持（`CONFIG_POWER_RESET_QCOM_PON=y` + `gpio-keys vol_up`）与 `hw_buttons.py`（待新内核实机复核）

## Phase 2 — 联网与持久化（进行中 🚧）
- [ ] 从 `/dev/sde4`（`modem`）提取 `wlanmdsp.mbn` + `bdwlan.*` 并点亮 `WCN3990` Wi-Fi (`ath10k_snoc`)
- [ ] 在 `/dev/sda14`（`cache`, 458 MB 空闲）部署免擦写 Android 的精简持久化桌面（或按用户授权划分独立分区）
- [ ] 在 Android 侧禁用 Flyme `flash_recovery` 自动还原，配合 `LinuxBoot.apk` 实现一键直进 Linux
- [ ] 实机运行 `dockerd` 容器验证

## Phase 3 — 原生显示与外设完善（规划中 ⏳）
- [ ] 接入主线 `panel-samsung-sofef00` DRM 驱动（解锁硬件背光控制与真正熄屏）
- [ ] 接入 Adreno 640 (`msm` DRM / `freedreno` Mesa) 硬件加速
- [ ] 电池电量 / 充电 (`pm8150b` / `qcom_spmi_vadc`) 与温度监控 (`qcom_spmi_temp_alarm`)
- [ ] 音频 (`cs48l32`) 与蓝牙 (`WCN3990` Cherokee)
- [ ] 将 `gt9886` 触控迁入主线内核驱动（IRQ 中断驱动取代用户态轮询，进一步降低功耗）
