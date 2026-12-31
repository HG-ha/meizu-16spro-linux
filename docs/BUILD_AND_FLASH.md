# 编译、系统定制与安全刷写指南

## 1. 本地编译（推荐：ARM64 Mac / Linux Docker）

`build-mac.sh` 在原生 ARM64 Docker 容器中编译上游 `torvalds/linux` **`v7.4`**，使用持久卷 `m1973-linux-src` 与 `m1973-ccache`，增量重编仅需 **35–60 秒**。

```bash
chmod +x build-mac.sh build-rootfs.sh
./build-mac.sh
```

输出文件位于 `out/`：
- `out/boot-meizu-m1973-linux.img`（Android boot.img v1，纯 Python 打包，无 Ubuntu `gki` 依赖）
- `out/Image.gz-dtb`
- `out/sm8150-meizu-m1973.dtb`

### 注入自定义作者与系统信息

内核与 Rootfs 均支持通过环境变量覆盖铭牌信息（无需改动源代码）：

```bash
# 自定义内核 uname -a 构建者与主机名
KBUILD_BUILD_USER="HG-ha" KBUILD_BUILD_HOST="meizu-16spro" ./build-mac.sh

# 自定义 /etc/os-release、/etc/lsb-release、/etc/motd、fastfetch 等信息
OS_AUTHOR="HG-ha" \
OS_NAME="Meizu 16s Pro Linux" \
OS_VERSION="7.4-m1973.1" \
OS_REPO="https://github.com/HG-ha/meizu-16spro-linux" \
OS_HOST="meizu-16spro" \
  ./build-rootfs.sh
```

> 提示：`/etc/os-release` 保留了 `ID=alpine`，确保 `apk` 等包管理脚本完全兼容。Rootfs 默认启用简体中文（`zh_CN.UTF-8`、`musl-locales`、`*-lang` 翻译包）及 `Asia/Shanghai` 时区，并自动裁剪非 `zh*`/`en*` 语言文件以节省内存。

## 2. GitHub Actions CI 编译

仓库包含 `.github/workflows/build-bootimg.yml`，推送到 GitHub 后可自动构建 `boot-meizu-m1973-linux.img` 并作为 Artifact 发布。

## 3. 安全刷写到 `recovery`（`/dev/sda13`）

### 方式 A：已在 Fastboot 中（首次刷写）
```powershell
fastboot flash recovery out\boot-meizu-m1973-linux.img
```
刷完后**不要**执行 `fastboot reboot recovery`（ABL 会忽略并进 Android），请手动**按住「音量+」再重启**进入 Linux。

### 方式 B：已在 Linux 7.4 中（推荐，秒级更新 + SHA-256 校验）

在手机 Telnet/SSH 中接收镜像并校验后写入 `/dev/sda13`：

```sh
# 手机端（假设 PC 已用 nc/python 发送到 9999 端口）
rm -f /tmp/r.img
nc -l -p 9999 > /tmp/r.img
# 严格核对文件大小、ANDROID! 魔数与 SHA-256 后再写入
ls -l /tmp/r.img
head -c 8 /tmp/r.img
sha256sum /tmp/r.img
# 确认与 PC 端 SHA-256 完全一致后执行：
dd if=/tmp/r.img of=/dev/sda13 bs=4M conv=fsync
sync
```

> [!WARNING]
> `/dev/sda13` 固定大小为 64 MB（`131072` 扇区），切勿向其他分区（尤其 `sda19` / `sda20` / `sda24`）执行 `dd`。
