# Meizu 16s Pro (`m1973`) Mainline Linux Port

本项目为 **魅族 16s Pro（Qualcomm SM8150-AC / `meizu16sPro` / `m1973`）** 的原生裸机 **Mainline Linux 6.14** 移植工程。

## 硬件基准（从真机 `/sys/firmware/devicetree/base` 提取）
- **SoC**: Qualcomm SDM855+ (`sm8150-ac`)
- **屏幕面板**: Samsung `SOFEF00M` AMOLED CMD (`dsi_sofef00m_amoled_cmd_display`, `dis_id=29B500`, `1080x2232@60Hz`)
- **Continuous Splash Framebuffer**: `0x9c000000` (size `0x02400000`, 36 MB)
- **RAM**: 6 GB LPDDR4X (`0x80000000+0x3cc00000`, `0xc0000000+0x80000000`, `0x140000000+0xc0000000`)
- **USB UDC**: `a600000.dwc3`
- **UFS**: `1d84000.ufshc`
- **调试串口**: `ttyMSM0` (`0xa90000`)
- **Touch / Audio / BT**: `gt9886` / `cs48l32` / `cherokee` (WCN3990)

## 阶段规划
- **Phase 1（当前）**：通过 GitHub Actions 编译 `sm8150-mainlining/linux` (6.14) + `sm8150-meizu-m1973.dtb` + BusyBox initramfs，打包为 `out/boot-meizu-m1973-linux.img`。使用 **`fastboot boot`** 临时从内存启动（**不擦写任何手机分区**），点亮 `simple-framebuffer` 并拉起 USB RNDIS 网络（`172.16.42.1`）+ Telnet shell。
- **Phase 2（下一步）**：接入主线 `panel-samsung-sofef00` DRM 驱动、`gt9886` 触控、`ath10k` WCN3990 Wi-Fi，构建完整 **Debian Trixie / postmarketOS GUI rootfs**（Phosh / XFCE4），并写入独立分区实现真机直启。

## 安全测试命令（不破坏 Android）
```powershell
adb reboot bootloader
fastboot boot H:\Workspace\OS\mainline\out\boot-meizu-m1973-linux.img
```
如需返回 Android，长按电源键重启即可。
