# Phicomm N1 深度定制编译工程（方案 B）

基于上游 `istoreos/istoreos`（`istoreos-25.12` / Linux 6.12）针对客厅斐讯 N1（`amlogic/meson`）的云端定制编译配方。

## 定制要点（方案 B）

1. **内核级 ZRAM `zstd` 压缩**：
   - 上游现网内核只开启了 `lzo-rle` / `lzo`（`CONFIG_ZRAM_BACKEND_ZSTD` 未启用）；
   - 本配方开启 `CONFIG_KERNEL_ZRAM_BACKEND_ZSTD=y`、`CONFIG_KERNEL_ZRAM_DEF_COMP_ZSTD=y`、`CONFIG_PACKAGE_kmod-lib-zstd=y` 与 `zram-swap`，并默认启 512 MiB `zstd` 压缩内存。
2. **保留核心运维与容器底座**：
   - 预置 `docker`、`dockerd`、`docker-compose`、`fstrim`（补齐现网缺失）、`curl`、`ca-bundle`、`openssh-sftp-server`、`kmod-tcp-bbr`、`e2fsprogs`、`parted` 与极简中文 LuCI（防火墙 / Dockerman / CPU 调频 / 包管理）。
3. **显式裁剪冗余插件与空转服务**：
   - 裁掉 `samba4`、`nfsd`、`rpcbind`、`modemmanager`、`adb-enablemodem`、`ttyd`、`ddnsto`、`quickstart`、`unishare`、`linkease`、`oaf`、`upnp`、`ddns` 及板载无用 Wi-Fi 驱动。
4. **内置 eMMC 延寿与首启幂等脚本**：
   - `files/etc/sysctl.d/99-n1-emmc.conf`：预置 `swappiness=80`、脏页写回延寿参数与 BBR；
   - `files/etc/uci-defaults/99-charon-n1`：首启固化 `zstd` ZRAM、`cronloglevel=8`、`log_size=128`、`/overlay` `noatime,commit=60` 挂载与 `/usr/bin/n1-status` 软链。

## 云端编译触发

在 GitHub 仓库的 **Actions -> Build Phicomm N1 iStoreOS (Plan B) -> Run workflow** 手动触发（默认分支 `istoreos-25.12`，全程约 1.5–2 小时）。构建结束会自动运行 `scripts/verify_image.sh` 校验：
- `gzip -t` 完整性；
- MBR `p1 <= 64 MiB`、`p2 <= 256 MiB`、`p4 == 0`（兼容现网 `/lib/upgrade/platform.sh` 分区约束且绝不触碰 `/mnt/data`）；
- 镜像尾部包含 `fwtool` 的 `phicomm,n1` 元数据。

## SSH 安全在线刷写 SOP（严禁盲目 `-F` 强刷）

下载产物 `*sysupgrade.img.gz` 与 `sha256sums.txt` 后，按以下步骤在线覆盖 `p1` (`/boot`) + `p2` (`/rom`)（保留 `p3` `/overlay` 与 `p4` `/mnt/data`）：

1. **全量配置备份**（N1 本机与远程双备份）：
   ```sh
   sysupgrade -b /mnt/data/n1-ops/sysupgrade-backup-$(date +%Y%m%d).tar.gz
   ```
2. **上传镜像到纯内存盘 `/tmp` 并核对 SHA256**：
   ```sh
   sha256sum -c sha256sums.txt
   ```
3. **强制干跑预检（必须通过再继续）**：
   ```sh
   sysupgrade -T /tmp/*sysupgrade.img.gz
   ```
4. **执行在线保留配置升级**（切入内存 `ramroot` 写入 `p1`/`p2` 后自动重启）：
   ```sh
   sysupgrade -v /tmp/*sysupgrade.img.gz
   ```
5. **重启后验收**：
   - 验证 `/sys/block/zram0/comp_algorithm` 含 `[zstd]`、`/proc/swaps` 约 512 MiB、`command -v fstrim` 可用；
   - 运行 `n1-status` 检查 HA（`XFF=200`）、`frpc` 隧道及 `/mnt/data` 完整保留。
