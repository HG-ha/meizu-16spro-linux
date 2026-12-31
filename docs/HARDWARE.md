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

## 6. Bootloader (`M1971` ABL) 已知特性

- `fastboot boot` 已被禁用（`FAILED (remote: 'unknown command')`）。
- `fastboot reboot recovery` 会忽略参数并直接重启进 Android。
- Flyme 启动时会运行 `flash_recovery` 服务，可能将 `/dev/sda13` 还原为官方 recovery。
- **进入 Linux 方式**：关机或重启瞬间，**先按住「音量+」不放，再按电源键**，看到企鹅画面后松开。
