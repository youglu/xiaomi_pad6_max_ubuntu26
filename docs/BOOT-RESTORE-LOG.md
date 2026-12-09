# Boot 镜像还原日志 · 2026-12-09

> **目标镜像**：`boot-yudi-v99-bk95-wifi5g_audio_ok.img`（2026-12-04 11:21，最后一个可启动版本）
> **SHA256**：`113499c571739955891bbcc41bd3aecdc987dd1ff3296cf62ff7072b8397d124`
> **还原结果**：新打包 boot.img SHA256 与原始 **完全一致**（字节级相等）

---

## 1. 故障现象

2026-12-09 下午重新编译 linux-sm8450-yudi 内核并打包 boot.img 后，`fastboot boot` 设备黑屏不启动。
根因：**Qualcomm SM8450 特有的 boot 内存映射地址被误写为通用 ARM64 布局**。

## 2. 根因定位

| 参数 | 错误值（通用 ARM64） | 正确值（SM8450） |
|---|---|---|
| `kernel_offset` | `0x00008000` | `0x10008000` |
| `ramdisk_offset` | `0x01000000` | `0x11000000` |
| `tags_offset` | `0x00000100` | `0x10000100` |
| `dtb_offset` | `0x01f00000` | `0x11f00000` |
| `cmdline` | 简化版 | 完整版（含 simplefb / ttyGS0 / ignore_loglevel 等） |

偏移差了整整 **0x10000000（256MB）**，ABI 启动时无法找到 ramdisk 和 DTB。

## 3. 还原操作步骤

### Step 1 · 从好 boot.img 提取三件套

```bash
unpack_bootimg \
  --boot_img output/boot/boot-yudi-v99-bk95-wifi5g_audio_ok.img \
  --out /tmp/v99

# 产物
/tmp/v99/kernel    (15M, gzip 压缩)
/tmp/v99/ramdisk   (7.7M, gzip 压缩的 initramfs cpio)
/tmp/v99/dtb       (215K)
```

同时用 `--format mkbootimg` 拿到原始打包参数：

```bash
unpack_bootimg --boot_img ... --format mkbootimg
# 输出即完整 mkbootimg 命令行，直接复用
```

### Step 2 · 拷贝到 output/ 目录

```bash
cp /tmp/v99/kernel    output/kernel/Image.gz
cp /tmp/v99/ramdisk   output/initramfs/yudi-initramfs.cpio.gz
cp /tmp/v99/dtb       output/dtb/sm8475-xiaomi-yudi.dtb
```

### Step 3 · 用正确参数重打包

```bash
mkbootimg \
  --header_version 2 \
  --pagesize 4096 \
  --base 0 \
  --kernel_offset 0x10008000 \
  --ramdisk_offset 0x11000000 \
  --second_offset 0x00000000 \
  --tags_offset 0x10000100 \
  --dtb_offset 0x11f00000 \
  --kernel    output/kernel/Image.gz \
  --ramdisk   output/initramfs/yudi-initramfs.cpio.gz \
  --dtb       output/dtb/sm8475-xiaomi-yudi.dtb \
  --cmdline   'earlycon=simplefb keep_bootcon console=tty0 console=ttyGS0,115200 ignore_loglevel loglevel=8 clk_ignore_unused pd_ignore_unused rootwait panic=0' \
  --output    output/boot/boot-yudi-20261209-v99restored.img
```

**校验**：`sha256sum` 与原始 v99 完全一致 ✅

### Step 4 · 源码树还原（可编译版本）

linux-sm8450-yudi 当前 HEAD 是 `981bf1a94`，v99-era 对应 git commit `7f9bbd3ec`。
采用 **checkout 文件而不移动 HEAD** 的方式，避免破坏当前提交历史：

```bash
cd linux-sm8450-yudi
git stash push -u -m "pre-v99-restore"     # 备份当前
git checkout 7f9bbd3ec -- .                 # 还原文件内容
git checkout -b restore/boot-working-v99    # 建分支
git add -A && git commit -m "restore: revert to v99 state"
```

还原后 linux-sm8450-yudi 仓库分支：`restore/boot-working-v99`
还原后 xiaomi_pad6_max_ubuntu26 仓库分支：`restore/boot-working-v99`

## 4. 相关联的仓库与分支

| 仓库 | 远程 URL | 还原分支 | 基线 commit |
|---|---|---|---|
| **linux-sm8450-yudi** | `https://github.com/youglu/linux-sm8450-liuqin.git` | `restore/boot-working-v99` | `f9787029a` |
| **xiaomi_pad6_max_ubuntu26** | `https://github.com/youglu/xiaomi_pad6_max_ubuntu26.git` | `restore/boot-working-v99` | 本仓库新建 |

## 5. 关键产物 SHA256

| 文件 | SHA256 |
|---|---|
| `boot-yudi-v99-bk95-wifi5g_audio_ok.img` | `113499c571739955891bbcc41bd3aecdc987dd1ff3296cf62ff7072b8397d124` |
| `boot-yudi-20261209-v99restored.img` | `113499c571739955891bbcc41bd3aecdc987dd1ff3296cf62ff7072b8397d124` |
| `boot-yudi-20261209-v2.img`（错误版本，**不要用**） | `e87fa74319b874a4058427d76f1a82c8e5b3c912bc63b118b13ed29408e99a17` |

## 6. Qualcomm SM8450 正确 boot 地址布局（备忘）

```
base          = 0x00000000
kernel_offset = 0x10008000   ← ABL 把内核加载到物理地址 0x10008000
ramdisk_offset= 0x11000000   ← ramdisk 在 0x11000000
tags_offset   = 0x10000100
dtb_offset    = 0x11f00000   ← boot header v2 的 DTB 字段
```

**不是**通用 ARM64 设备常用的 `0x8000` / `0x01000000` —— SM8450 有 256MB 的高地址偏移。

建议后续把 `scripts/mk-boot-v2-avb.sh` 和 `scripts/mk-bootimg.sh` 里的默认 offset 修正为 SM8450 正确值，避免再踩这个坑。

## 7. 从好 boot.img 恢复的标准套路（通用）

任何 boot.img 相关问题都可以按这个顺序排查：

```bash
# 1. 解析好镜像的打包参数
unpack_bootimg --bootimg GOOD.img --format mkbootimg
# → 直接产出完整 mkbootimg 命令行

# 2. 提取 kernel/ramdisk/dtb
unpack_bootimg --bootimg GOOD.img --out /tmp/recover
# → /tmp/recover/{kernel,ramdisk,dtb}

# 3. 用相同参数重打包
mkbootimg --kernel /tmp/recover/kernel ...（按步骤 1 的参数）
# → 校验 sha256 是否与原始一致（应相等）

# 4. 验证
fastboot boot new.img    # 测试启动，不写分区
```
