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
2. 主线 ath11k 驱动**不支持**用 DT `local-mac-address` 固定（已确认源码无
   `of_get_mac_address`/`local-mac-address` 处理），所以不能靠 DTS 解决。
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
