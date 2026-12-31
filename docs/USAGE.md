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

## 3. 触控键盘与实体按键

| 操作 | 效果 |
| :--- | :--- |
| 点击底部 Dock **键盘图标** | 唤起 / 隐藏 **Onboard** 暗色触控键盘（`Compact` 布局，含 `Ctrl`/`Alt`/`Esc`/`Tab`/方向键） |
| 同时按下 **音量+ & 音量-** | 快捷切换 Onboard 触控键盘 |
| 短按 **电源键** | 打开 OLED 电源菜单（键盘 / 纯黑息屏防烧屏 / 重启 / 关机） |
| 按 **音量+ / 音量-** | 调节软件音量（0–100%）并弹出顶部 HUD 提示条 |
| 长按 **电源键 10s** | PMIC 硬件强制复位（重启回手机系统） |

> 说明：当前使用 `simple-framebuffer` 时，硬件屏幕背光 PWM 尚未接管；菜单中的「OLED 息屏」通过全屏纯黑窗口关闭 AMOLED 像素发光，点击屏幕或再按电源键即可瞬间唤醒。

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
