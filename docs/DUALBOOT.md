# 双系统切换（Android ↔ Ubuntu）

yudi 上 Android 与 Ubuntu 共存，**两个系统都从 slot A 启动**。切换的方式不是切
slot，而是把目标系统的 boot 镜像写入 `boot_a`，回读校验后重启。

## 为什么不做 slot 切换

- `super` 只有一套动态分区，Android 无法从 slot B 启动。
- 这台设备的 ABL 切换 slot 时还要求同步交换 `_a`/`_b` 分区对的 type GUID，
  并联动 UFS boot LUN；只改属性位的切换会让两边镜像都无法加载。
- 因此 `boot_b` 保持原厂状态不动，双系统只共用 `boot_a`。

## 镜像库

未安装的那份镜像存放在 Ubuntu rootfs（`yudi-root`，`/dev/sda36`）上，Android
只读挂载该分区访问：

```
/var/lib/yudi-switch/
├── ubuntu/
│   ├── boot.img        # Ubuntu boot（header v2，含 DTB）
│   └── SHA256SUMS
├── android/
│   ├── boot.img        # Android boot（header v4，当前为 Magisk 补丁版）
│   └── SHA256SUMS
├── state.json
└── switch.log
```

## 组件

| 位置 | 路径 | 作用 |
|---|---|---|
| Ubuntu | `/usr/local/sbin/yudi-switch` | 校验、写入、回滚、重启 |
| Ubuntu | `/usr/local/share/applications/yudi-reboot-to-android.desktop` | 桌面“重启到 Android”图标（`pkexec`） |
| Android | Magisk 模块 `yudi_boot_ubuntu` | 模块页“操作”按钮 / `su -c boot-ubuntu` |
| Android | 模块 `service.sh` | 每次开机冻结 `com.android.updater`，防止 OTA 切槽破坏双系统 |

源码位置：

```
device/ubuntu/usr/local/sbin/yudi-switch
device/ubuntu/usr/local/share/applications/yudi-reboot-to-android.desktop
device/android/yudi_boot_ubuntu/{module.prop,action.sh,service.sh,system/bin/boot-ubuntu}
scripts/install-switch.sh        # 部署 Ubuntu 侧
scripts/build-magisk-module.sh   # 构建 Android 侧 zip
```

## 安装

### Ubuntu 侧

```bash
scripts/install-switch.sh
```

脚本通过 USB 网络 SSH（默认 `root@192.168.42.2`）安装脚本与桌面项，并把
Ubuntu / Android 两份 boot 镜像上传到 `/var/lib/yudi-switch`。可用环境变量
`UB=`、`AN=` 指定镜像，`DEV=` 指定设备地址。

安装后验证：

```bash
/usr/local/sbin/yudi-switch status
# boot_a     /dev/sde14 (201326592 bytes)
# live       ubuntu
# ubuntu     ready, MATCHES boot_a
# android    ready
```

### Android 侧

```bash
scripts/build-magisk-module.sh
```

生成 `out/yudi_boot_ubuntu-v0.1.zip`（内置 Android/Ubuntu 两份完整 boot 镜像，
用于挂载 yudi-root 失败时兜底）。在 Magisk 管理器中安装该 zip，重启后生效。

> Android 必须有 root（当前为 Magisk 31.1，补丁 boot
> `output/recovery/boot_a-magisk.img`，原厂 kernel + Magisk ramdisk）。

## 使用

- Ubuntu → Android：桌面“重启到 Android”，或 `yudi-switch to-android`
- Android → Ubuntu：Magisk 模块页“操作”按钮，或 `su -c boot-ubuntu`

两端执行的都是同一套流程：校验目标镜像 → 确认 `boot_a` 当前是另一系统的已知
镜像 → 写入 → `sync` + 回读 SHA256 比对 → 失败自动写回且不重启。

## 安全机制

1. 镜像必须与 `SHA256SUMS` 一致，且 boot header 类型匹配目标系统
   （v2 + page 4096 + DTB = Ubuntu；v3/v4 = Android）。
2. 只有 `boot_a` 当前内容能被识别为“另一系统镜像”时才允许写入；被手动刷写过
   的未知镜像会被拒绝。
3. 写入后回读整分区 SHA256，不一致立即写回原镜像并停止，不重启。
4. Android 侧会临时清除 `boot_a` 及其父磁盘的只读标志，结束后恢复。
5. 不修改 GPT、`super`、`userdata`、`persist`、`modem`。

## 镜像更新

| 场景 | 操作 |
|---|---|
| Ubuntu boot 升级（如 v85） | Ubuntu 上 `yudi-switch import-ubuntu <boot.img>`，再重建 Magisk 模块并重装 |
| Android 重新打 Magisk 补丁 | Ubuntu 上 `yudi-switch import-android <patched-boot.img>`，再重建 Magisk 模块并重装 |
| 只更新 Android 模块兜底镜像 | 重跑 `scripts/build-magisk-module.sh` 并重装 zip |

## 实测记录（2026-12-02）

| 测试 | 结果 |
|---|---|
| Ubuntu（v84）→ Android 13 / MIUI V14.0.6.0 | 成功，Android 正常启动 |
| 在 Android 上挂载 yudi-root（ext4，rw） | 成功，可读写镜像库 |
| Android → Ubuntu（Magisk 模块 action） | 成功，回读校验通过，重启进 Ubuntu |
| 回到 Ubuntu 后 `yudi-switch status` | `live ubuntu, MATCHES boot_a` |
| Magisk root | `uid=0 context=u:r:magisk:s0` |

## 刷ubuntu时将android刷坏处理

- 找到平板上现在运行的版本的原固件包，解压，本次修怎么是重新刷入原厂以下镜像后恢复正常
boot.img
recovery.img
vbmeta.img
vbmeta_system.img
vendor_boot.img
注意a/b分区，用fastboot 获得当前激活的分区，刷写时指定激活的分区，例如当前是a区处于激活，则用以下命令：
```
fastboot flash boot_a  镜像路径/boot.img
fastboot flash boot_a  镜像路径/vendor_boot.img
fastboot flash boot_a  镜像路径/recovery.img
fastboot flash boot_a  镜像路径/vbmeta.img
fastboot flash boot_a  镜像路径/vbmeta_system.img
```

## 限制与风险

- Android 侧需要 root；无 root 时只能在 Ubuntu 侧单向切换，Android 侧退回 fastboot。
- 模块内置镜像与镜像库可能不一致。镜像库优先；兜底镜像变化后需重装模块。
- OTA 被冻结。升级 Android 前应先恢复原厂分区表与 boot，升级后重新部署双系统。
- 若 `boot_a` 被外部工具改写，切换会被拒绝，需用 `import-*` 同步镜像库。