# 硬件参数与逆向笔记（Meizu 16s Pro / `m1973`）

所有参数均来自真机 **Flyme 8.1.9.0A**（`PKQ1.190616.001`，`4.14.83-perf+`）的 `/sys/firmware/devicetree/base`、`stock-dtbo.img`（`dtbo_idx=4`）以及主线 `Linux 7.4.0` 实机探测。

---

## 1. 基础平台

| 项目 | 参数 |
| :--- | :--- |
| 机型 / 代号 | Meizu 16s Pro / `meizu_16sPro_CN` / `m1973`（Fastboot `product: M1971`） |
| SoC | Qualcomm SDM855+ (`sm8150-ac`) |
| 内存 | 6 GB LPDDR4X（Linux 可用 `5535204 kB` ≈ 5.3 GiB） |
| 闪存 | Samsung `KLUDG4UHDB-B2D1` 128 GB UFS（LUN `sda`–`sdf`） |
| 屏幕 | Samsung `SOFEF00M` AMOLED CMD (`dsi_sofef00m_amoled_cmd_display`, `dis_id=29B500`, `1080×2232@60Hz`) |
| 调试串口 | `ttyMSM0` (`0xa90000`, `115200n8`) |

## 2. 内存映射与保留区域

```text
memory@80000000:
  0x0 0x80000000 + 0x0 0x3cc00000
  0x0 0xc0000000 + 0x0 0x80000000
  0x1 0x40000000 + 0x0 0xc0000000

reserved-memory:
  xbl_aop_mem       0x85e00000 (0x00140000)
  removed_region    0x86200000 (0x05500000)
  wlan_fw_mem       0x8bc00000 (0x00180000)
  cont_splash       0x9c000000 (0x02400000, 36 MB -> simple-framebuffer)
  ramoops           0x9f800000 (0x00080000, 512 KB)
  mzversion_mem     0x9f880000 (0x00001000)
  cdsp_sec_mem      0xa4c00000 (0x05000000)
```

## 3. 关键分区表（只读勘察）

| 分区 | 用途 | 容量 / 备注 |
| :--- | :--- | :--- |
| `/dev/sda13` | `recovery` | 64 MB（`131072` 扇区），**当前 Linux 启动镜像存放处** |
| `/dev/sda14` | `cache` | ext4，~488 MB（约 458 MB 空闲） |
| `/dev/sda18` | `custom` | ext4，~975 MB（约 287 MB 空闲） |
| `/dev/sda19` | `system` | Android 系统分区（**未修改**） |
| `/dev/sda20` | `vendor` | 含 `a640_gmu.bin`、`a640_zap.*`、`goodix_firmware.bin`、`goodix_cfg_group.bin` |
| `/dev/sda24` | `userdata` | 109.6 GB，FBE 加密（**未修改**） |
| `/dev/sde4` | `modem` | 只读挂载，含 `wlanmdsp.mbn`、`bdwlan.*`、`modem.mdt`、`adsp.*` |
| `/dev/sde17` | `dtbo` | 1.1 MB，对应 `androidboot.dtbo_idx=4` |

## 4. 触控屏：Goodix GT9886 (Normandy)

- **总线**：`qupv3_se17_i2c`（`&i2c17` @ `0xc80000` -> `/dev/i2c-0`），`100 kHz` 纯 FIFO PIO 模式（移除 `dmas`/`dma-names`）。
- **地址**：`0x5d`。
- **供电**：`pm8150_l17`（`vreg_l17a_3p0`, `2.856V–3.008V`）。
- **GPIO**：`reset = GPIO 54`（DTS `ts_reset_hog` 拉高），`irq = GPIO 117`（被 `dtbo` `fragment@92` 由 `0x7a` 覆盖为 `0x75`）。
- **关键坑点（已修复）**：芯片上电默认处于 **I2C Doze 模式**，直接读寄存器会返回陈旧/垃圾字节。向 **`0x30F0` 写入 `0xAA`** 并轮询 **`0x3100 == 0xBB`** 后，即可稳定读到：
  - PID (`0x4535`): `b'9886'`
  - VID (`0x453d`): `07 02 02 18`
  - 坐标事件 (`0x4100`): `[0] & 0x80` 就绪，`[1] & 0x0f` 手指数量，随后每点 8 字节（`id`, `x` LE16, `y` LE16, `w`），读后写 `0x00 -> 0x4100` 清中断。

## 5. 实体按键

在 `dtbo_4.dts` 与主线 `pm8150.dtsi` 中确认：

| 按键 | 硬件路径 | Linux 键值 | 关键配置 |
| :--- | :--- | :--- | :--- |
| 电源键 | `pm8150` `pon@800` -> `pon_pwrkey` | `KEY_POWER` (116) | 必须设置 **`CONFIG_POWER_RESET_QCOM_PON=y`**（否则子设备不会 populate） |
| 音量- | `pm8150` `pon@800` -> `pon_resin` | `KEY_VOLUMEDOWN` (114) | 同上，`status = "okay"` |
| 音量+ | `pm8150_gpios` pin 6（低有效） | `KEY_VOLUMEUP` (115) | `gpio-keys` + `pins = "gpio6"; input-enable; bias-pull-up; power-source = <1>;` |

## 7. 屏幕面板与背光 (`SOFEF00M` AMOLED CMD)

来自 `stock-dtbo.img`（`dtbo_idx=4`，`qcom,mdss_dsi_sofef00m_amoled_fhd_cmd`）的实测参数：

| 项目 | 参数 |
| :--- | :--- |
| 模式 | **`dsi_cmd_mode`**（4 lanes，`RGB888`，非 video burst） |
| 分辨率 / 时序 | `1080×2232@60Hz`：`hfp=66, hpw=20, hbp=66`，`vfp=8, vpw=4, vbp=12`，`clock=166763 kHz`，物理尺寸 `68×141 mm` |
| 供电 | `vddio` = TLMM `GPIO 41`（`1.8V`，高有效）；`vci` = TLMM `GPIO 42`（`3.0V`，高有效） |
| 控制引脚 | `reset` = TLMM `GPIO 6`（`<1 10, 0 10, 1 10>`，Linux DTS 配 `GPIO_ACTIVE_LOW`）；`te` = TLMM `GPIO 8`（`mdp_vsync`） |
| 背光 / 息屏 | DCS `0x51`（大端 `0..1023`，`0x53 0x28`）；息屏 `0x28`（20ms）+ `0x10`（120ms） |
| 主线驱动 | `patches/0001-drm-panel-sofef00-add-meizu-m1973.patch`（`samsung,sofef00m-m1973`，`#17` 已随冷启动默认自动加载验证：`card1-DSI-1` `1080×2232` + 纯 `modesetting`、`ae94000.dsi.0` `0..1023` 背光调节、`bl_power=4` & `fb0/blank=4` 真硬件息屏/唤醒均 `rc=0` 且无 `underrun`/`flip_done` 超时；仅切换期有一组无害 `cont_splash` `0x9c000400` SMMU context fault） |

## 8. 其余外设审计（来自 `dtbo_4.dts` + 只读固件分区盘点）

| 子系统 | 硬件芯片 / 节点 | 固件位置 | 当前状态 |
| :--- | :--- | :--- | :--- |
| Wi-Fi | Qualcomm `WCN3998` (`18800000.wifi`, `qmi-chip-id 0x30224`, `board-id 0xff`) | `/dev/sde4` `wlanmdsp.mbn` + `bdwlan.bin`（`Board ver: 11`）→ `board.bin` + `modem.mdt/b*` | **已冷启动实机验证可用（2.4 / 5 GHz VHT80）✅**：Flyme 实机证实加载 `bdwlan.bin`（`0x11`）；原厂 `WLAN.HL.3.0-02768-QCAHLSWMTPLZ-1.212629.1` 固件要求在 STA `WMI_VDEV_START_REQUEST_CMDID` 前先创建 `WMI_PEER_TYPE_BSS` peer（否则 2 ms 返回 `status=0xffffffff`），由 `patches/0001-ath10k-wcn3990-precreate-bss-peer.patch`（仅改动 `mac.c` 并限定 `ATH10K_HW_WCN3990`）在 `vdev_start` 前预建、在 `ath10k_sta_state(NOTEXIST->NONE)` 复用并在异常/卸载时清理。实测 `nmcli` 直连 5 GHz（`585.0 MBit/s VHT-MCS 7 80MHz VHT-NSS 2`, `-36 dBm`）及 2.4 GHz（`-27 dBm`），IPv4/IPv6 双栈、网关/公网 Ping `0%` 丢包、DNS 与 NTP 对时后 HTTPS `200`（`0.074s`）全通 |
| 蓝牙 | Qualcomm `WCN3998` Cherokee (`uart13`, `hci0`, `SOC 0x40010224`) | `/dev/sde5` `crbtfw21.tlv` / `crnv21.bin`（回退 Alpine `linux-firmware-qca` `.zst`） | **已冷启动实机验证可用（原生蓝牙 5.0 `Version: 0x09`）✅**：DTS 使用上游 `qcom,wcn3998-pmu` / `qcom,wcn3998-bt`，`btqca.c` 原生加载 `qca/crbtfw21.tlv` + `crnv21.bin`；`start_services.sh` 加入 PMU 上电竞态自动重绑重试（冷启动实测自动恢复并绑定 `8A:C1:BD:3A:32:18 BlueZ 5.88 [default]`），右上角统一 OLED 蓝牙图标直达自研 `bt_settings.sh` |
| GPU | Adreno 640 | `/dev/sda20` `a640_gmu.bin`, `a640_zap.*` | `msm.ko` 已编入，待与显示子系统联调 |
| 视频编解码 | Qualcomm Venus | `/dev/sde4` `venus.mdt/b*` | `venus-core/dec/enc.ko` + `videocc-sm8150.ko` 已编入，待 DTS 启用验证 |
| 音频 | 双 **Cirrus `CS35L41`**（`spi8`）+ `AQT1000` + `WSA881x` + `ADSP` | `/dev/sda20` `cs35l41-*.wmfw/.bin` + `/dev/sde4` `adsp.*` | 未适配（无 ALSA 声卡节点） |
| 线性马达 | **Awinic `AW8697`**（`@0x5a`，reset `GPIO 25`）+ PM8150B `qcom,haptics` | `/dev/sda20` `awinic_haptic_params.bin`, `aw_165..175hz.bin` | 未适配（主线 `aw86927.ko` 已编入待核查兼容） |
| 屏下指纹 | `qcom,qbt1000` / `goodix,fingerprint` | `/dev/sda20` `goodixfp.mdt/b*` | 未适配（需 TZ/TA 与用户态服务） |
| NFC | `nxp,pn544` | 需核查固件与 NCI I2C 节点 | 未适配（`nxp-nci_i2c.ko` 已编入） |
| 相机与闪光灯 | Qualcomm CamSS + `qpnp-flash-led-v2` | `/dev/sda20` `CAMERA_ICP.elf` | 未适配（`leds-qcom-flash.ko` 已编入） |
| 充电与电量计 | `SMB1390` / `SMB1355` + PM8150B FG（`3600 mAh`） | — | 当前用 PM8150B ADC (`vbat_sns`/`usb_in_v_div_16`) 实时估算 %；标准 Fuel Gauge / 快充未接入 |
| 传感器 / 自动旋转 | `SLPI` 协处理器 | `/dev/sde4` `slpi.mdt/b*` | 未接入（无 IIO 加速度计，已支持手动四向旋转） |
| 深度休眠 | `cpuidle` / Suspend-to-RAM | — | 当前 `cpuidle.off=1` 保障稳定 |
| 蜂窝基带 | `MPSS` (`remoteproc_mpss`) | `/dev/sde4` `modem.mdt/b*` | `#17` 冷启动已由 `wifi-init` 自动拉起 `remoteproc0`（`running`）以服务 WCN3998 Wi-Fi QMI；蜂窝数据拨号未适配 |
| 温度监测 | 27 路 thermal zone | 内核内置 | **已就绪**（CPU/GPU/WLAN/PMIC 实时温度） |

## 9. Bootloader (`M1971` ABL) 已知特性

- `fastboot boot` 已被禁用（`FAILED (remote: 'unknown command')`）。
- `fastboot reboot recovery` 会忽略参数并直接重启进 Android。
- Flyme 启动时会运行 `flash_recovery` 服务，可能将 `/dev/sda13` 还原为官方 recovery（需 Magisk 防还原模块保护）。
- **进入 Linux 方式**：关机或重启瞬间，**先按住「音量+」不放，再按电源键**，看到企鹅画面后松开。
- **`重启 Linux` 按钮（已实机验证 ✅）**：通过 ARM64 `SYS_reboot(RESTART2, "recovery")` 写入 PM8150 PON `mode-recovery = <0x1>`，实测无需按「音量+」直接冷重启回到 Linux `#17`（约 6–8 秒）。
