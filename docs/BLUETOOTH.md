# 蓝牙（WCN6855 / QCA6490）—— BD 地址导致 hci0 停留在 unconfigured

## 现象

蓝牙固件能正常下载，但控制器不可用：

```
Bluetooth: hci0: QCA setup on UART is completed
hciconfig hci0:
    BD Address: 00:00:00:00:5A:AD  ACL MTU: 0:0  SCO MTU: 0:0
    DOWN RAW
btmgmt info -> Index list with 0 items
hciconfig hci0 up -> Can't init device hci0: Operation not supported (95)
```

## 根因

1. `hpnv21g.bin` 中的默认 BD 地址是占位值（`00:00:00:00:5A:AD`），控制器启动后
   沿用了它，地址从未被真正编程。
2. `qca_check_bdaddr()`（`drivers/bluetooth/btqca.c`）读到控制器地址与 NVM 内
   地址相同，判定地址无效，置 `HCI_QUIRK_USE_BDADDR_PROPERTY`。
3. 该 quirk 要求设备树提供 `local-bd-address`。DTS 未提供时 `public_addr` 为
   ANY，驱动无法写入地址，`hci_dev_setup_sync()` 把设备标记为
   `HCI_UNCONFIGURED`，于是 `hci0` 保持 `DOWN RAW`，`hciconfig up` 返回
   `-EOPNOTSUPP (95)`。

## 修复

在 `arch/arm64/boot/dts/qcom/sm8475-xiaomi-yudi.dts` 的 bluetooth 节点加入
真实地址（小端字节序，BD_ADDR 反转）：

```dts
&uart20 {
	bluetooth {
		compatible = "qcom,wcn6855-bt";
		local-bd-address = [ 12 13 8b 9c 1a f4 ];  /* F4:1A:9C:8B:13:12 */
		...
	};
};
```

地址来源：Android 侧 `dumpsys bluetooth_manager` 的 `AdapterProperties.Address`
（yudi 实测 `F4:1A:9C:8B:13:12`），不是通用 OUI，也不使用其他设备的数据。

对应镜像：`output/boot/boot-yudi-v84-btaddr.img`（仅 DTB 变化，内核 Image 不变）。

## 验证

```
hciconfig -a
    BD Address: F4:1A:9C:8B:13:12  ACL MTU: 1024:7  SCO MTU: 240:4
    UP RUNNING PSCAN
btmgmt info -> Index list with 1 item
    addr F4:1A:9C:8B:13:12 version 12 manufacturer 29 ... powered ...
```

## 注意

- `qcom,local-bd-address-broken` 仅用于控制器不支持 vendor 写地址命令的平台，
  yudi 不需要。
- 更换蓝牙模组或恢复原厂 NVM 后，需重新从 Android 侧确认真实地址。
- 修改后需重编 DTB 并重新打包 boot（DTB 通过 `scripts/mk-yudi-abl-dtb.sh`
  生成 ABL 兼容版本）。
