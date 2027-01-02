# 桌面使用、键盘按键与排错手册

## 1. USB 网络与远程登录

开机后手机通过 `a600000.dwc3` 自动枚举为 **Remote NDIS Compatible Device**：
- 手机 IP：`172.16.42.1/24`
- PC 端（自动或手动设为）：`172.16.42.2/24`
- Telnet（initramfs 裸机 shell，免密 root）：`172.16.42.1:23`
- SSH（进入 Alpine rootfs 后）：`ssh root@172.16.42.1`（默认密码 `linux`）

## 2. 启动 GUI 桌面与设备守护进程

将 `alpine-m1973-gui.tar.gz` 解压至 `/mnt/alpine`（2 GB `tmpfs`）并绑定 `/dev` `/proc` `/sys` `/run` 后：

```sh
# 1. 启动 udev 与 SSH
chroot /mnt/alpine /sbin/udevd --daemon
chroot /mnt/alpine /usr/sbin/sshd

# 2. 启动单实例 GT9886 十指多点触控守护进程（务必确保仅运行一个实例）
pkill -f gt9886_touch.py 2>/dev/null || true
chroot /mnt/alpine /usr/bin/python3 /usr/local/bin/gt9886_touch.py >/tmp/gt9886.log 2>&1 &

# 3. 启动 XFCE4 桌面
chroot /mnt/alpine /usr/local/bin/start-gui >/tmp/gui.log 2>&1 &
sleep 5

# 4. 应用 OLED Aurora 主题、圆角安全区与 Dock 按钮
chroot /mnt/alpine /usr/local/bin/rice_desktop.sh

# 5. 启动实体按键守护进程（电源菜单 / 音量 HUD / 组合键唤起键盘）
chroot /mnt/alpine /usr/bin/python3 /usr/local/bin/hw_buttons.py >/tmp/hw_buttons.log 2>&1 &
```

## 3. 触控键盘、边缘手势与实体按键

| 操作 | 效果 |
| :--- | :--- |
| 点击输入框 / 底部 Dock **键盘图标** / **音量+ & 音量-** | 自动或手动唤起 / 隐藏自研微信风暗色拼音触控键盘（支持上滑输符号、横竖屏自适应） |
| 短按 **电源键** | 硬件息屏（加载 `msm_drm` 后自动走 `bl_power=4` + DPMS off，后台保持运行）；否则纯黑 OLED 息屏 |
| 长按 **电源键 (≥0.65s)** / Dock **电源图标** / **右上角下拉** | 打开 Flyme 风格控制中心（亮度/息屏/Wi-Fi/旋转/键盘/重启 Linux/重启 Flyme/关闭窗口/关机） |
| **左/右边缘向内滑动** | 返回上一页（`Alt+Left`） |
| **底部居中向上滑动** | 显示桌面（`Ctrl+Alt+D`） |
| 单指轻点 / 长按 / 双指拖动 / 双指捏合 | 打开 / 右键菜单 / 自然滚动 / 终端及应用内缩放 |
| 按 **音量+ / 音量-** | 调节目标音量（0–100%）并弹出顶部 HUD 提示条（息屏状态下立刻亮屏） |
| 长按 **电源键 10s** | PMIC 硬件强制复位 |

## 4. 内置设置工具与驱动模块测试

- **`Wi-Fi 与网络设置`**（`/usr/local/bin/wifi_settings.sh`）：检测到 `wlan*` 后自动扫描连接；未就绪时诚实提示。
- **`显示与屏幕旋转`**（`/usr/local/bin/m1973-display.py`）：支持四向切换（`normal`/`left`/`right`/`inverted`），同步壁纸、触控坐标映射与键盘布局；`msm_drm` 就绪后支持免重启 XRandR 瞬时旋转与真实亮度滑块。
- **`关于本机`**（`/usr/local/bin/m1973-about.py`）：动态探测内核、内存、显示、背光、Wi-Fi、蓝牙、电池与各外设状态。
- **`#17` 内核子系统默认状态**：
  - 显示（`msm_drm` + `sofef00m-m1973` + 纯 `modesetting`）、Wi-Fi（`WCN3998` / `remoteproc0` + `ath10k_snoc` + `wpa_supplicant` + `nm-applet`）与蓝牙（`qcom,wcn3998-bt` BT 5.0 + `blueman-applet`）均已集成进 `start_services.sh` 自动启动（分别可用 `ENABLE_MSM_DRM=0` / `ENABLE_WIFI=0` / `ENABLE_BT=0` 禁用）。
  - Wi-Fi 关键前提：`extract_firmware.sh` 会从只读 `/dev/sde4` 复制真机 `bdwlan.bin` → `/lib/firmware/ath10k/WCN3990/hw1.0/board.bin` 并**删除**不兼容的 `board-2.bin` / `board-2.bin.zst`（排错日志见 `/tmp/wifi_init.log`）。未连接热点前托盘 `nm-applet` 会显示红叉断开图标，点击控制中心「Wi-Fi」磁贴即可一键选网连接。
  - 蓝牙 5.0 若需手动重新初始化：确保 `/sys/module/firmware_class/parameters/path` 为 `/mnt/alpine/lib/firmware` 且 `/lib/firmware/qca/crbtfw21.tlv` / `crnv21.bin` 就绪，重绑 `serial0-0` 后通过 `bluetoothctl` 的 `menu mgmt` -> `select 0` -> `public-addr <MAC>` 激活（排错日志见 `/tmp/bt_init.log`）。

## 4. 常见排错

### 触控没反应或出现双指抖动
检查是否误启动了多个 `gt9886_touch.py` 实例（会争抢 `/dev/i2c-0`）：
```sh
ps | grep gt9886
cat /proc/bus/input/devices | grep -A 5 gt9886
```
应该只看到 **一个** `meizu-m1973-gt9886-mt`。

### 查看实体按键事件是否正常
```sh
cat /proc/bus/input/devices
# 应看到 pm8941_pwrkey / pm8941_resin / gpio-keys
```

### 桌面软件与 Docker
- Alpine 软件源查询：`apk search <pkg>` / `apk add <pkg>`（需联网或从 PC 中转）。
- 查看系统铭牌与硬件概览：`fastfetch` 或 `cat /etc/os-release`。
