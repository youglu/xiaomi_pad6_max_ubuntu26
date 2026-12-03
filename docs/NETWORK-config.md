# 网络地址固定说明（MAC / IP）

记录 yudi（Xiaomi Pad 6 Max 14）在 Ubuntu 26.04 下 USB RNDIS 与 Wi-Fi 的固定 MAC/IP 方案。

## 现象

- 每次重启后 Wi-Fi（wlp1s0）的 MAC 与 IP 都会变化，导致 SSH 地址不稳定。
- 早期 `usb0`（RNDIS）也出现过 MAC/IP/接口名随机，已较早修复。

## 根因

1. **ath11k 固件每次启动给出的“永久 MAC”本身就在变**（例如跨启动出现
   `00:03:7f:12:11:65` / `…12:e2:74` / `…12:27:ed` / `…12:b3:30`）。
   因此把 NetworkManager 的连接设为 `wifi.cloned-mac-address=permanent`
   **无效**——`permanent` 取的就是这个每启动变化的固件 MAC。
2. ~~主线 ath11k 驱动**不支持**用 DT `local-mac-address` 固定~~（**2026-12-03 更正**：
   实测 `ath11k_mac_register()` 在 `pdevs_macaddr_valid=false` 时调用
   `device_get_mac_address()`，DT `local-mac-address` 是有效的，详见下文
   「5G 弱信号修复 → MAC 为全 0」。当时的 cloned-mac-address 方案仍可作为兜底）。
3. MAC 变化 → DHCP 每次分配不同 IP。

## 解决方案

ath11k 支持 `set_mac_address`（实测 `ip link set wlp1s0 address <mac>` 生效）。
因此把 NetworkManager 的 Wi-Fi 连接 `802-11-wireless.cloned-mac-address`
设为**字面量固定 MAC**（不是 `permanent`/`stable`/`random`），NM 激活时会主动
把接口 MAC 设为该值，跨重启保持。

固定值：`00:03:7f:12:27:ed`

```
FIXED=00:03:7f:12:27:ed
for c in gogogo_5G gogogo_2.4G t1; do
    nmcli con modify "$c" wifi.cloned-mac-address $FIXED
done
```

- 持久化位置：`/etc/NetworkManager/system-connections/*.nmconnection`
  中的 `[802-11-wireless] cloned-mac-address=00:03:7F:12:27:ED`。
- 新增 Wi-Fi 连接时需同样设置（NM 无全局 `cloned-mac-address` 默认值）。
- 换指定 MAC 时改上面的字面值即可；如需硬固定 IP（不依赖 DHCP），可把活动连接
  改为 `ipv4.method=manual` 并填地址/网关/DNS。

## USB RNDIS（已固定）

在 initramfs 里设置 gadget 端地址（见 `rootfs/initramfs/init`）：

- `functions/rndis.usb0/dev_addr  = 02:11:22:33:44:02`（设备 usb0）
- `functions/rndis.usb0/host_addr = 02:11:22:33:44:01`（主机侧，接口名稳定为 `enx021122334401`）
- `usb0` 静态地址 `192.168.42.2/24`
- NetworkManager 中把 `usb0` 设为 unmanaged（`/etc/NetworkManager/conf.d/99-yudi-usb0.conf`），
  避免 NM 接管后清掉地址导致掉线。

## 验证（重启后）

```
wlp1s0 mac = 00:03:7f:12:27:ed
wlp1s0 ip  = 192.168.9.170/24    # 与重启前一致
ssh root@192.168.9.170           # 正常
usb0 mac   = 02:11:22:33:44:02
usb0 ip    = 192.168.42.2/24
```

结论：重启后 Wi-Fi 与 USB 的 MAC、IP 均保持稳定。

---

# 5G 弱信号修复（WCN6855：厂商 HSP2.0 固件 + 本机 BDF）

> 验证日期：2026-12-03；内核：`6.17.0-rc1-g981bf1a945eb-dirty`；
> 固件：`WLAN.HSP.2.0.c2-00057-QCA6490`；PCI `17cb:1103` / 子系统 `17cb:0108`。

## 现象

- 2.4G 正常（-32 dBm / 270 Mbps），5G 极弱：同位置约 **-80 dBm**，只能单流低速，
  甚至扫不到/连不上 5G。
- 同一台机器在 Android 下同位置为 **-41 dBm / 2401 Mbps**，排除天线硬件损坏。

## 根因

1. **BDF 选错**：本机是 QCA6490 变体（子系统 `17cb:0108`），但主线 `board-2.bin`
   只会按 `bus=pci,qmi-chip-id=18` 回退命中**通用参考 BDF**，而非本机 BDF
   （厂商侧为 `qca6490/bd_m80gf.elf`）。5G 前端/链路校准缺失 → 接收极弱。
2. **regdb 限制**：主线 `regdb.bin` 把 5G 信道全部标记为 `no IR`，无法主动发起 5G。
   换成厂商 `regdb_xiaomi.bin` 后 5G 信道恢复 `IR`（20/23/33 dBm）。
3. **固件与 BDF 必须配套**：厂商 BDF 配上游固件会在 BDF 下载阶段超时
   （`failed to wait board file download request: -110`），因此必须整套使用厂商固件。

## 修复内容

### 1. 四个固件文件

| 文件 | 来源 | 大小（.zst） | sha256 |
|---|---|---|---|
| `amss.bin.zst` | 厂商 `amss20.bin`（HSP2.0.c2-00057） | 2 320 414 | `11fe9522…1d3143` |
| `m3.bin.zst` | 厂商 `m3.bin` | 116 275 | `3475ffce…916dff` |
| `board-2.bin.zst` | 由厂商 `bd_m80gf.elf` 重新封装 | 6 111 | `7b1030b0…8fa0f7` |
| `regdb.bin.zst` | 厂商 `regdb_xiaomi.bin` | 2 616 | `eb7fdfa7…8ac9b5` |

原始文件在厂商 `modem_b.img`（f2fs）挂载后的 `/image/qca6490/` 下。

### 2. board-2.bin 重新封装

厂商给的是 ELF 格式的裸 BDF（`bd_m80gf.elf`，payload 从 0x400 开始），需要包成
ath11k 容器格式：

- magic：`QCA-ATH11K-BOARD\0`，各段按 4 字节对齐；
- 外层 IE `id=0`（容器头）→ 内层 name IE `id=0`（长度必须等于名字长度、不带 NUL）
  → data IE `id=1`；
- 写入两个名字，保证兼容不同的探测结果：
  - `bus=pci,vendor=17cb,device=1103,subsystem-vendor=17cb,subsystem-device=0108,qmi-chip-id=18,qmi-board-id=255`
  - `bus=pci,qmi-chip-id=18`

### 3. 部署位置（两处都要）

- **initramfs**（开机首次加载驱动用）：`lib/firmware/ath11k/WCN6855/hw2.0/{amss,m3,board-2,regdb}.bin.zst`；
  同时 `hw2.1/` 下放同名文件或符号链接。
- **rootfs**（运行时重载模块用）：`/lib/firmware/ath11k/WCN6855/hw2.0/` 同样四个文件，
  `hw2.1/` 用符号链接指回 `hw2.0/`。

### 4. MAC 为全 0（必须修）

厂商固件下 WMI ready event 不回填 MAC；单射频时 `pdevs_macaddr_valid` 恒为 false，
驱动退回读 `device_get_mac_address()`，无 DT 属性则为全 0 → 网卡 `00:00:00:00:00:00`、
NetworkManager 显示 unavailable、`nmcli con up` 报 `No suitable device found`。

在 boot 镜像 DTB 的 `wifi@0` 节点写入（MAC 按实机替换）：

```bash
fdtput -t bx <dtb> /soc@0/pcie@1c00000/pcie@0/wifi@0 \
    local-mac-address 00 03 7f 12 27 ed
```

或用 `ip link set wlp1s0 address <mac>` / NM `cloned-mac-address` 临时兜底。
注意 `local-mac-address` 必须在 **PCIE 设备节点**（`ab->dev` 的 of_node）上。

### 5. 镜像

v94 复用 v93 的内核与 DTB，仅替换 initramfs 中的固件并给 DTB 加 MAC：

```bash
python3 tools/aosp-mkbootimg/mkbootimg.py --header_version 2 --pagesize 4096 \
  --kernel <v93/kernel> --ramdisk <新 initramfs.cpio.gz> --dtb <打补丁后的 dtb> \
  --cmdline "earlycon=simplefb keep_bootcon console=tty0 console=ttyGS0,115200 ignore_loglevel loglevel=8 clk_ignore_unused pd_ignore_unused rootwait panic=0" \
  --output output/boot/boot-yudi-v94-wifi.img
fastboot flash boot_a output/boot/boot-yudi-v94-wifi.img
```

## 验证结果

| 指标 | 修复前（上游固件/BDF） | 修复后（厂商固件/BDF） | Android 对照 |
|---|---|---|---|
| 5G 频点/带宽 | 5180 MHz | 5180 MHz / 160 MHz | 5180 MHz |
| 5G 信号 | ≈ -80 dBm | **-19 ~ -21 dBm** | -41 dBm |
| 5G 速率 | 216 Mbps / 单流 | **2401.9 Mbps / MCS11 / 2 流** | 2401 Mbps |
| 接口 MAC | 变化的固件 MAC | 00:03:7f:12:27:ed（DT 固定） | — |
| 2.4G | 正常 | 正常（-32 dBm / 270 Mbps） | 正常 |

`iw dev wlp1s0 station dump` 中 `tx failed 0`、`beacon loss 0`；两条接收链
`[-18, -41] dBm`（约 22 dB 差异，属天线/前端物理差异，近场不影响 2×2 MCS11）。

## 防覆盖保护

`linux-firmware` 升级或手动拷贝可能把固件换回上游版本，导致 5G 回退。仓库提供：

```bash
scripts/install-wifi-firmware-guard.sh        # DEV=root@<ip> 可覆盖默认地址
```

安装内容：

| 项目 | 路径 |
|---|---|
| 参考副本 | `/usr/local/lib/yudi-wifi-firmware/`（安装时从设备当前固件复制，先校验 sha256） |
| 校验/修复脚本 | `/usr/local/sbin/yudi-wifi-firmware-guard` |
| APT 钩子 | `/etc/apt/apt.conf.d/99-yudi-wifi-firmware`（`DPkg::Post-Invoke`） |
| 开机自检 | `yudi-wifi-firmware-guard.service`（oneshot，已 enable） |

脚本行为：逐个 `cmp` 参考副本与 `/lib/firmware/.../hw2.0/`，不一致就还原；
同时保证 `hw2.1/` 的四个条目指向 `hw2.0/`。

## 回滚

- 镜像：刷回保留的 `boot-yudi-v93-audio.img`（上游固件 + 无 MAC 补丁）。
- 固件：`apt install --reinstall linux-firmware-qualcomm-wireless` 后，从
  `/usr/lib/firmware/ath11k/WCN6855/hw2.0/` 拷回 `/lib/firmware/` 对应位置；
  或直接删除 `/usr/local/lib/yudi-wifi-firmware` 并禁用 guard 服务。

## 注意事项

- 本机 `/lib/firmware` 与包的 `/usr/lib/firmware` 是**两个独立目录**，固件必须放在
  `/lib/firmware`（内核默认搜索路径）。
- 不要单独替换其中某一个文件：amss / board-2 / regdb 必须成套使用厂商版本。
- 160 MHz 落在 DFS 信道（36–64，中心 5250），遇到雷达会切信道短暂断流；
  追求绝对稳定可在路由器侧改 80 MHz。
- 当前 `hw2.1` 是符号链接（rootfs），initramfs 内可能是真实副本，升级时两处都要同步。

