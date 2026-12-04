# DTS Porting — yudi (Xiaomi Pad 6 Max 14)

基线：`yzddmr6/linux-sm8450-liuqin` 分支 `liuqin-6.17`（Linux 6.17.0-rc1）。
主线已有 `sm8475-xiaomi-yudi.dts` 骨架，本阶段在其上做增量适配，不重建整树。

工作副本：`linux-yudi/arch/arm64/boot/dts/qcom/sm8475-xiaomi-yudi.dts`
构建树：WSL2 `/opt/src/linux-sm8450-liuqin`（脚本 `scripts/yudi-build-wsl.sh`）

## 证据来源

| 优先级 | 来源 | 用途 |
|---|---|---|
| 1 | 运行时设备树 `/proc/device-tree`（root 采集，26922 节点） | 最终生效的 GPIO/中断/供电事实 |
| 2 | 官方 `dtbo-40-id0-rev0.dts`（Android 13 MIUI 14） | 板级节点原始写法 |
| 3 | liuqin 主线 DTS | Mainline 绑定写法参照，非硬件事实来源 |
| 4 | 设备 `/sys`、dmesg、`sensorservice` | 交叉验证 |

## 第一批：I2C 补全与按键

| 节点 | 地址/总线 | 关键属性 | Reuse |
|---|---|---|---|
| hall lid / tablet | GPIO10 / GPIO23 | `SW_LID`、`SW_TABLET_MODE`，pull-up，debounce 150ms | NEW |
| `keyboard@4c` | i2c13 @a94000 | irq GPIO50（data）/ GPIO46（wakeup），reset GPIO83，wake GPIO42，vdd `pm8350c_l13`，dvdd `pm8350c_l12` | PARTIAL |
| `redriver@28` (PS5169) | i2c9 @a84000 | enable GPIO58，cc-orientation GPIO91；`status=disabled`（无驱动） | NEW |
| `nfc@54` (NTAG5) | i2c9 @a84000 | pu GPIO125，hpd GPIO120；`status=disabled`（无驱动） | NEW |
| `pm8350c_l1` | — | 修正骨架 `regulator_name` 拼写错误 | FULL |

键盘 compatible 说明：厂商节点为 `nanosic,803`，上游驱动/绑定只认 `nanosic,wn8030`，
DTS 使用通用名并在注释记录厂商 ID；供电两路已在 DTS 中如实描述。

## 第二批：USB-C / 电源

| 节点 | 内容 | 依据 |
|---|---|---|
| `&usb_1` | 删除 `select-utmi-as-pipe-clk` | 该属性仅适用于纯 USB2 |
| `&usb_1_dwc3` | `dr_mode=otg`、`usb-role-switch`、`role-switch-default-mode=host`、双 PHY | UCSI 对未知外设报 `USB_ROLE_NONE`，默认 peripheral 会掉 xHCI |
| `&usb_1_qmpphy` | `qcom,sm8475-qmp-usb3-dp-phy`，`vdda-phy=pm8350c_l10`，`vdda-pll=pm8350_l1`，portselect gpio91 | SM8475 combo PHY，与 liuqin 一致 |
| `pmic-glink` | UCSI connector，hs/ss/sbu 三 endpoint，power/data dual | 厂商存在 pmic-glink；无温度 ADC 通道故省略 |
| `typec-mux@42` | `fcs,fsa4480`，接 `pmic_glink_sbu` | 运行时 `i2c@994000/fsa4480@42`；vcc 可选故不填 |
| `regulators-4` | PMR735B：l1 912mV、l2 1.2V、l4 1.8V、l5 800mV、l6 480–904mV（无 l3/l7） | 运行时 `rpmh-regulator-ldof*` 读取 |
| `&wcn6855_pmu` | 补 `vddpmumx=pmr735a_s2`、`vddpmucx=pm8350_s11` | liuqin 同平台拓扑 |

## 已知缺口（驱动侧）

1. `dvdd-supply`：上游 `hid-nanosic` 只取 `vdd`。已加最小补丁
   （`devm_regulator_get_optional("dvdd")` + 开关电成对处理），并同步
   `nanosic,wn8030.yaml`。**补丁位于构建树，需在正式分支中复核。**
2. `eusb2_repeater` 的 `reset-gpio` 不被上游 schema/driver 识别；
   需要在驱动中加入 reset gpio 处理或改用 pinctrl 方案。
3. PS5169 / NTAG5 / KTZ8866 / NT36532 均为本项目自研或厂商驱动，
   无上游 schema，`dtbs_check` 会报 “failed to match any schema”，属预期。
4. `pcie@1c00000` 使用 `qcom,pcie-sm8550` compatible 但沿用 sm8450 时钟名，
   需决定改 compatible 还是改 clock-names。
5. `videocc`/`camcc` power-domains 数量、`qmp-ufs-phy` 缺 power-domains 属骨架既有问题。

## 构建与验证

```sh
# DTB
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- qcom/sm8475-xiaomi-yudi.dtb
# schema
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- CHECK_DTBS=y qcom/sm8475-xiaomi-yudi.dtb
```

当前状态：DTB 编译通过（119,351 字节），schema 告警 35 条，均属上述 3/4/5 类。
产物：`output/dtb/sm8475-xiaomi-yudi.dtb`

## 配置片段

`linux-yudi/config/yudi.config`：面板 NT36532、KTZ8866 背光、NVT 触摸、
HID_NANOSIC、UCSI/PMIC-GLINK/FSA4480、QMP combo PHY 等。
`CONFIG_DRM_MSM` 及其 panel/backlight 依赖被 tristate 依赖固定在 `=m`，
需与 initramfs 模块一起加载。

## 双 DSI 配对核对（2026-11-26）

结论：**现有 endpoint 配对正确，无需修改**，只需在 DTS 里把约束注释固定下来。

关键点：`nt36532_probe()` 拿到的 `dsi->dev.of_node` 是 **`panel@0`**（DSI 设备节点），
不是 DSI host 节点。因此
`of_graph_get_remote_node(node, 1, -1)` 取的是 panel 的 `port@1`，
经 `panel_in_1 → mdss_dsi1_out` 得到 `mdss_dsi1` 这个 **DSI host 节点**，
随后 `of_find_mipi_dsi_host_by_node()` 才能命中并注册第二条链路。
（此前误判为 port@1 指向 panel 自身会 `-EPROBE_DEFER`，是按 host 节点解读造成的。）

编译后 DTB（`dtc -I dtb -O dts`）实测的 phandle 解析：

| 引用 | 实际指向 |
|---|---|
| `panel@0` 的父节点 | `dsi@ae94000`（mdss_dsi0，带 `qcom,master-dsi`） |
| `panel@0/port@0` → 0xf5 | `dsi@ae94000` 的 `port@1` endpoint，`data-lanes = <0 1 2 3>` |
| `panel@0/port@1` → 0xf6 | `dsi@ae96000` 的 `port@1` endpoint，`data-lanes = <0 1 2 3>` |
| `dsi@ae96000` phys | 0xf7 = `dsi1_phy`；`assigned-clock-parents = <0xec 0> <0xec 1>` 指向 **dsi0_phy** |

对照树内参考实现 `sm8250-xiaomi-elish-common.dtsi`（同为 nt36523 系列双 DSI，
`display_panel` 挂 `mdss_dsi0`、双 `port@`、`master-dsi` 在 dsi0），结构完全一致。
另确认 `0/1` 即 `dt-bindings/clock/qcom,dsi-phy-28nm.h` 的
`DSI_BYTE_PLL_CLK`/`DSI_PIXEL_PLL_CLK`。

厂商 DT 的 `qcom,dsi-ctrl-num` / `qcom,dsi-phy-num` 都是两 cell `<0 1>`，
不存在"主控是 DSI1"的信息，故 master 放在 dsi0 无冲突。

## ABL 启动链与自带 DTB 的 boot 镜像（2026-11-27）

实测结论（推翻此前假设）：**vendor_boot 不是正确的注入点**。stock vendor_boot 的 DTB 段
是 **6 个基础平台 FDT**（`scripts/list-vendorboot-dtbs.py` 可复现）：

| # | offset | size | model | compatible | msm-id |
|---|---|---|---|---|---|
| 1 | 0x14f2000 | 480776 | Cape LTE Only | qcom,cape-v2 | 0x21c |
| 2 | 0x1567608 | 480764 | Cape | qcom,cape | 0x212 |
| 3 | 0x15dcc04 | 480812 | **CapeP** | qcom,capep | **0x213** |
| 4 | 0x1652230 | 392795 | Diwali HSP | qcom,diwali | 0x1fa |
| 5 | 0x1771d7c | 392782 | DiwaliP | qcom,diwalip | 0x223 |
| 6 | 0x19a88bc | 500319 | Waipio | qcom,waipio | 0x1c9 |

本机是 **#3 capep**，再由 ABL 套用 dtbo 分区里 `entry.40`
（`Yudi based on Qualcomm Technologies, Inc SM8475`，`board-id 0x10008`、
`xiaomi,miboard-id 0xb`）才得到运行时 DT。上一次替换的 #1（cape-v2）本机根本不用。

参考项目 `xiaomipad-6pro-mainline` 的结论（`tools/lib/build-bootimg.sh` 注释）：
ABL 对**镜像携带的 DTB**强制套用 stock DTBO，套用失败即中止启动；主线 DTB 因缺少
`__symbols__` 而必然失败。

### 已完成的离线产物

1. `scripts/extract-abl-dtbs.py` → `/opt/work/yudi-abl/dtbs/dtb-01..06.dtb` +
   `/opt/work/yudi-abl/overlays/entry.0..49`（dtbo.img 头部与条目均为大端）。
2. `tools/lib/abl-symbols.py`（参考项目）注入 `__symbols__` 并集 + sink：
   50 overlay / 6 base / **1781 符号**，sink phandle 0x148 → `/opt/work/yudi-abl/input.dtb`。
3. `scripts/mk-boot-v2-avb.sh` → `output/boot/boot-yudi-v2-sink.img`
   （header v2、`dtb_size=0x35ae7`、`dtb_addr=0x01f00000`、AVB hash footer、填满 boot 分区）。

根节点身份属性已写入 DTS：`qcom,msm-id = <0x213 0x10000 0x21c 0x10000 0x212 0x10000>`、
`qcom,board-id = <0x10008 0x0>`、`xiaomi,miboard-id = <0xb 0x0>`
（**本机 hwid.project=11，不是 liuqin 的 0x10**）。

注意：`fdtoverlay` 的离线套用结果（44/50）**不能代表 ABL**——用同一个 entry.40 套到
stock capep 基础 DTB 也只有 15/50 成功，而真机每天都能正常启动，说明高通 `ufdt` 的
overlay 语义与上游 libfdt 不同。因此该步骤只能靠真机验证。

## 2026-11-27 真机实验结果（重要，推翻此前结论）

| boot 分区内容 | 屏幕现象 | 结论 |
|---|---|---|
| v4，无 DTB（ABL 用 vendor_boot 的 capep + overlays） | 小米 Logo 显示约 10s → 重启循环 | ABL 正常；内核在 vendor DT 下 panic（panic=10 生效） |
| v2，**原厂 capep dtb-03 原样** | 小米 Logo 常驻，不重启 | **ABL 接受 boot 分区的 DTB**；内核在 vendor DT 下死挂 |
| v2，主线 DTB（镜像 stock 身份属性 + sink） | **全黑，连 Logo 都没有** | ABL 在初始化显示之前就出问题 → 主线 DTB 缺少 ABL 需要的厂商显示节点 |
| v2，主线 DTB（自行声明 msm-id/board-id/miboard-id） | 全黑 | 同上 |

由此确认：

1. boot 分区携带 DTB 的方案在 yudi 上**可行**（ABL 会用它，并照常套 overlay）；
2. 主线 DTB 会让 ABL 连 splash 都不画 —— ABL 的连续开机画面依赖 DT 里的厂商
   `mdss_dsi*`/panel 节点，主线 DT 里没有；
3. 但即使 ABL 正常（原厂 DTB），**主线内核仍然死挂**，说明问题不止在 DT；
4. 目前没有可用的日志通道：`pstore` 的 console/pmsg 区 Android 侧都读不出来
   （Android 内核未开 console 后端，pmsg 写入后重启仍为空），USB gadget 也未枚举。

initramfs 侧已修复的致命 bug：`/bin/busybox` 之前是 **x86-64** 版本（arm64 无法执行），
已换成 Ubuntu arm64 静态 busybox；模块集裁剪到 30 个；init 改为「先 USB、后存储、最后显示」。

## 日志通道（2026-11-27，解决上述第 4 条）

### 结论：不用物理串口，用 `earlycon=simplefb` 把日志画到屏幕上

排查 uart7 后确认量产机没有可用调试串口：

| 事实 | 证据 |
|---|---|
| uart7 = `serial@99c000`，compatible `qcom,geni-debug-uart` | `sm8450.dtsi:1608` |
| 物理引脚 GPIO26(RX)/GPIO27(TX)，function `qup7` | `sm8450.dtsi:4331-4343` |
| 厂商 DT 的 `stdout-path` 确实指向它 | 运行时 DT `chosen/stdout-path` = `/soc/qcom,qup_uart@99c000:115200n8` |
| 但厂商 cmdline 带 `msm_geni_serial.con_enabled=0` | `01-cmdline-bootconfig.txt` |
| 参考项目明确记录该 UART 量产机未引出 | `sm8475-xiaomi-liuqin.dts:68-69`："names the GENI debug UART, **which is not brought out on a retail unit**" |

liuqin 的做法（`device/configs/liuqin-firstboot.config`、`tools/lib/build-bootimg.sh`）
是在 ABL 留下的 splash framebuffer 上跑 earlycon，比任何 initcall 都早，
正好覆盖我们"内核在 initramfs 之前就死挂"的场景。

### 关键前提：诊断镜像必须用 stock dtb-03，不能用主线 DTB

主线 DTB 下 ABL 不画 splash → 显示通路未建立 → simplefb 无处可画（全黑）。
而 stock capep dtb-03 会让 ABL 正常初始化显示并画 Logo（已实测），
同一配置下主线内核仍然死挂 —— 这正是唯一能看见死挂点的组合。

| 产物 | 说明 |
|---|---|
| `scripts/split-dtbseg.py` | 从 `vendor_boot_image.dtb` 拆出 6 个基础 DTB；#3 = capep，msm-id `0x213` |
| `yudi-abl/dtbs/dtb-03.dtb` | 诊断 base |
| `scripts/yudi-diag-overlay.dts` | 注入 `/chosen` 的 simplefb 节点 + 诊断 bootargs |
| `scripts/mk-diag-boot.sh` | 合成 + 断言属性存活，导出 `.cmdline` |
| `output/boot/dtb-03-diag.dtb` | 480,930 字节，已生成并校验通过 |
| `scripts/mk-boot-diag.sh` | 组装 boot 镜像（需 WSL2 的 mkbootimg/avbtool） |

stock dtb-03 的 `/chosen` 实测只有 `bootargs`/`stdout-path`/`phandle`，
**缺 `#address-cells`/`#size-cells`/`ranges`** —— 缺了这三项
simplefb 的 `of_address_to_resource()` 返回 `OF_BAD_ADDR` 并静默不输出，
overlay 已补齐。

overlay 后已验证 ABL 依赖项完好：`qcom,msm-id = <0x213 0x10000>`、
`qcom,board-id = <0x00 0x00>`、`compatible = "qcom,capep"`、
`__symbols__` 1451 个（与 base 完全一致，ABL 仍可套 dtbo-40）。

### framebuffer 参数：地址/大小已证实，几何待真机确认

| 参数 | 值 | 来源 | 可信度 |
|---|---|---|---|
| 地址 | `0xb8000000` | 运行时 DT `splash_region/reg` | **已证实** |
| 大小 | `0x2b00000` (43MB) | 同上 | **已证实** |
| 宽×高 | 1800×2880 | 推断（同 SoC+同 2880×1800 面板+同 ABL 世代，沿用 liuqin） | **待确认** |
| stride | 7200 | 同上 | **待确认** |
| 格式 | `a8r8g8b8` | 同上 | **待确认** |

`scripts/verify-splash-fb.sh` 在真机 Android 上跑一次即可确认
（`/sys/class/graphics/fb0/` → `/proc/iomem` → `dumpsys SurfaceFlinger` → `/dev/mem`）。
几何错了不会变砖，只是屏幕无输出或花屏，改后重跑 `mk-diag-boot.sh` 即可。

### 第二通道：ramoops 必须内置

运行时 DT 有 `ramoops@0xa7000000`（4MB = console 2MB + pmsg 2MB），主线 DTS 已如实复制。
但 `output/kernel/yudi_defconfig` 显示 `CONFIG_PSTORE_RAM=m`、
`# CONFIG_PSTORE_CONSOLE is not set`、`# CONFIG_PSTORE_PMSG is not set` ——
内核在 initramfs 加载模块前就死挂，ramoops 作为模块永远不会注册，
这才是此前"pmsg 写入后重启仍为空"的真实原因（不是 Android 侧的问题）。
已在 `linux-yudi/config/yudi.config` 全部改为 `=y`。

### 诊断 bootargs（已导出到 `output/boot/dtb-03-diag.cmdline`）

```
earlycon=simplefb keep_bootcon console=drm_log console=tty0
initcall_blacklist=simplefb_driver_init initcall_debug ignore_loglevel loglevel=8
clk_ignore_unused pd_ignore_unused rootwait panic=0 panic_on_oops=1
hung_task_panic=1 softlockup_panic=1 watchdog_thresh=5 qcom_q6v5_pas.slpi_auto_boot=0
```

针对本次故障模式的关键项：

- `panic=0` —— 此前 v4 镜像 `panic=10` 导致循环重启，永远看不到现场；现在画面定格
- `softlockup_panic=1` + `hung_task_panic=1` + `watchdog_thresh=5` —— 把"死挂"转成带栈回溯的 panic 直接显示
- `initcall_debug` —— 死挂前的最后一个 initcall 就是根因位置
- 故意不含 `mtdoops.dump_oops`：那会经 block2mtd 写 `/dev/block/sda15`，属于对分区的写入；持久化日志改走 ramoops，不碰闪存

### WSL2 侧构建顺序

（2026-11-27 更新：构建环境已迁到本机原生 Linux，WSL2 方案作废，见下节）

## 2026-11-27 构建环境迁移到本机（原生 Linux）

旧 WSL2 树（/opt/src/linux-sm8450-liuqin）随 Windows 环境丢失，本机
`linux-sm8450-liuqin/` 只是残缺 sparse checkout。已重建：

| 项 | 位置 | 说明 |
|---|---|---|
| 内核树 | `linux-6.17/` | 浅克隆 `yzddmr6/linux-sm8450-liuqin@liuqin-6.17`（ed0dad5d2，6.17.0-rc1） |
| mkbootimg | `tools/aosp-mkbootimg/` | AOSP commit 954bc3ea（与参考项目同版本） |
| avbtool | `tools/avb/avbtool.py` | LineageOS android_external_avb lineage-21.0 |
| busybox | 取自 rootfs `/usr/bin/busybox` | arm64 静态，已验证 |

树内重放了两处此前只存在于 WSL 树的补丁（已用
`scripts/compare-panel-init.py` 验证 113/113 与厂商 DT 一致）：

1. `panel-novatek-nt36532.c`：0x12/0x13→0x30/0x31、`51 5c` 单字节、
   `51 0f ff` 字节序、新增 `yudi_off_sequence`（ff 27 / d1 20 / ff 10）
2. `hid-nanosic.c`：可选 `dvdd-supply`（`devm_regulator_get_optional`，
   -ENODEV 降级），与 DTS 的 `pm8350c_l12` 对接

构建命令（全部本机可跑）：

```sh
# 内核（Image.gz 14,658,947 / DTB 119,882 / modules）
cd linux-6.17 && make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- -j32 Image.gz dtbs modules
# initramfs（30 模块闭包，2,012,216 字节）
bash scripts/mk-initramfs-local.sh
# 诊断 DTB + boot 镜像
bash scripts/mk-diag-boot.sh dtb
bash scripts/mk-boot-diag.sh
```

产物（校验和见 `output/boot/checksums-diag.txt`）：

- `output/boot/boot-yudi-diag.img`（192MB，header v2，dtb_addr 0x01f00000，
  AVB hash footer NONE；kernel/ramdisk/dtb/cmdline 已逐项 cmp 验证）
- `output/recovery/boot_a-stock-mui14.img`（从原厂包提取的回滚镜像，
  sha256 c65c5794…，弥补 A 槽全零备份）

## ⚠️ 安全告警：A 槽分区备份无效

审计 `../partition_backup_full/` 发现：

| 文件 | 状态 |
|---|---|
| `boot_a.img` (192MB) | **全零** |
| `vendor_boot_a.img` (96MB) | **全零** |
| `dtbo_a.img` (24MB) | **全零** |
| `boot_b` / `vendor_boot_b` / `dtbo_b` | 有效，但属另一固件（`yudi:12/OS3.0.3.0.VMHCNXM`，HyperOS/Android 12），与本机运行的 MIUI14 不同 |
| `vbmeta_a/b`、`abl_a`、`xbl_a`、`modem_a`、`persist`、`devinfo` | 有效 |

原因是备份时 A 槽正在挂载使用，`dd` 读回全零。
`docs/FEASIBILITY.md` 第 14 行"分区备份齐全，具备恢复能力"的说法**不成立**，需修正。

**实际恢复能力来自原厂包**，已确认存在且完整：
`/run/media/youg/diskE1/roms/yudi/yudi_images_mui14.tgz`
内含 `boot.img`、`vendor_boot.img`、`dtbo.img`、`vbmeta.img`、`super.img`
（目录 `yudi_images_V14.0.6.0.TMHCNXM_13.0/images/`）。
另有独立 `/run/media/youg/diskE1/roms/yudi/boot.img`（ANDROID! magic，192MB）。

建议：任何写 boot 分区前，先从 mui14 原厂包解出 `boot.img` 作为回滚镜像，
不要依赖现有 A 槽备份。

## 下一阶段

1. 接上 yudi 真机跑 `scripts/verify-splash-fb.sh`，确认 framebuffer 几何
2. WSL2 重编内核（simplefb earlycon + pstore 内置）并组装诊断镜像
3. 首次真机启动取得死挂点日志，据此定位根因
4. 音频评估：主线无 `cs35l43` 支持，8 颗功放需独立方案
5. 充电/电量：`pmic_glink` 电池通道与 fg1/fg2 对接验证

## 2026-12-01 ADSP 认证修复与外接 DP 现状（v75 已验证）

### 1. ADSP remoteproc 认证失败（-22 EINVAL）已修复

- 现象：`q6v5_pas 3000000.remoteproc: failed to authenticate: -22`，adsp 始终 `offline`，
  进而 `pmic-glink` 无 PDR → typec/altmode 全链路不可用。
- 根因（DTS 缺陷，非固件问题）：`sm8450.dtsi` 的 `rmtfs_mem` 就在 `memory@9fd00000`
  （0x280000，带 `qcom,vmid = MSS_MSA`）。yudi 又定义了同址的 `adsp_mem@9fd00000`
  （0x3100000）。仅 `delete-node/ &adsp_mem` 而不删 `rmtfs_mem` 时，两者同址被 dtc
  **合并成一个节点**，ADSP 的 `memory-region` 继承了 `"qcom,rmtfs-mem"` 与 `vmid` 属性，
  固件内存被当作 RMTFS/MSS 区处理，TrustZone hashing 不通过 → EINVAL。
- 修复：在板级 DTS 中同时 `delete-node/ &rmtfs_mem;`（与 liuqin 一致）后再重建
  `adsp_mem@9fd00000`。修复后 adsp `running`，`pmic-glink` 收到 `audio_pd`/`charger_pd`，
  `typec port0`/`port0-partner` 出现，`fsa4480` 绑定成功（`3-0042 -> fsa4480`）。

### 2. 外接 DisplayPort 现状与结论

- DP 控制器 / QMP 组合 PHY 已在 DTS 启用：`card0-DP-1` 正常枚举（内置 DSI-1 不受影响）。
- 插入 USB-C 显示器后：HPD 到达 DP 控制器，但 `msm_dp` 反复报
  `DP PHY initialization failed: -110`（ETIMEDOUT，PHY serdes PLL 锁不上）。
- 定位链：
  1. altmode 未协商出 DisplayPort — `port0-partner` 无 0xff01 SVID，
     `supported_accessory_modes` 仅 `analog_audio debug`；
  2. 未切 DP → `fsa4480` 不把 SBU 切到 DP → AUX/DPCD 读不到 → 链路速率=0 → PHY PLL 不锁；
  3. vendor 的 `ucsi_glink` 明确依赖 **PS5169**（Parade redriver），主线无该驱动，
     这很可能是 yudi DP altmode 缺失的硬前置。
- 为使 typec supplier 链完整而尝试把 dwc3 改为 OTG + usb-role-switch + QMP USB3 PHY，
  结果 **启动阶段黑屏且 USB 不枚举**（recovery 失败），已回退为 USB2-only。
  后续若再试，必须先用 pstore/ramoops 抓 panic，不要直接刷入。

### 3. 当前工作基线

- 可启动镜像：`output/boot/boot-yudi-v75-adspfix.img`（ADSP 修复 + 内置屏 + Wi-Fi/USB 调试）。
- 有效 DTS 改动仅两处：`delete-node/ &rmtfs_mem`（ADSP 修复）、DP/QMP/fsa4480 节点启用。

### 4. 黑屏日志通道结论（2026-12-01 实测，修正上文“用 pstore 抓”）

- pstore/ramoops：`ramoops@a7000000` 可注册（`console [ramoops-1] enabled`），但**跨重启不保留**
  （两次干净 v75 重启后 `/sys/fs/pstore` 均为空，systemd 归档目录也空）。
- logfs 通道（initramfs 写 `/dev/sda13`(LOGFS)/`dmesg.log`）可用，但**每次启动覆盖**，
  且该 dump 由 initramfs 触发；v77 的挂死发生在内置驱动 initcall 阶段（早于 initramfs），
  因此 logfs 也抓不到。
- 屏上 `earlycon=simplefb`：只在 **stock dtb-03(capep) 基底让 ABL 画 splash(0xb8000000)** 时可用；
  主线 DTB 下全黑。抓早期 initcall 挂死需走 `scripts/mk-diag-boot.sh` 诊断链。

## PS5169 外接 DP redriver 移植（2026-12-01 起）

### 硬件与 DT

- 位置：`i2c@a84000/ps5169@28`，`compatible = "mi,ps5169"`，I2C 地址 **0x28**。
- `mi,ps5169-enable = <60 58 0>`（enable GPIO），`qcom,cc_orientatoin = <60 91 0>`（orientation GPIO）。
- 引脚：`pinctrl-0/1` = `ps5169_en_active`/`ps5169_en_sleep`。
- 作用：USB3/DP 线性 redriver，vendor 的 `ucsi_glink` 依赖它在 DP altmode 下切换通道/均衡。
  很可能是当前 altmode 未上报 DisplayPort 的硬前置。

### 参考实现（已存入仓库）

- `kernel/files/reference/ps5169-lineage-moto-sm8475.c`：LineageOS motorola sm8475 的
  vendor 风格驱动（502 行），含完整寄存器映射（0x50–0x5e DP/USB TX EQ、gain 等）、
  `enable_gpio`/`orientation_gpio` 控制、以及基于 `ucsi_glink`/`redriver` 的 UCSI 事件切换。
- `kernel/files/reference/ps5169-upstream-patch.txt`：上游主线补丁
  `drivers/usb/typec/mux/ps5169.c`（Esteban Urrutia），用 `typec_mux` + `drm_aux_bridge`。

### 移植方案

1. 以 LineageOS 驱动为寄存器/时序权威，改造成主线 API：
   - 用 `typec_switch`/`typec_mux` 注册替代 vendor `redriver_register`；
   - 用主线 `pmic-glink` altmode（本仓库 `drivers/soc/qcom/pmic_glink_altmode.c` 已有 `dp_alt`）
     的 DP 通知回调驱动 PS5169 进入 DP/USB 模式，替代 vendor `ucsi_glink`；
   - 保留 `enable_gpio`/`orientation_gpio` 读取与上电时序。
2. 板级 DTS 增加 `ps5169@28` 节点（映射 vendor 的消歧：enable 60/58、orientation 60/91、
   pinctrl、reg 0x28），并让 typec altmode 依赖它就绪。
3. 内核配置新增 `CONFIG_TYPEC_MUX_PS5169`（M），先做模块，避免影响启动。
4. 目标验证顺序：模块 probe 成功 → 插 DP 显示器后 altmode 上报 0xff01 → DP PHY 不再 -110
   → `card0-DP-1` connected + 读 EDID。

### 观测约束

- 调试 PS5169 期间不得改动 dwc3 为 OTG（会黑屏且无日志）；保持 v75 的 USB2-only。
- 若需早期日志，改用 stock dtb-03 诊断链；常规功能验证走 Wi-Fi SSH（IP 会变，用 USB 192.168.42.2）。

### 验证结果（2026-12-02）

- PS5169 驱动已落地并可 probe：`geni_i2c a84000.i2c` + `ps5169 4-0028: PS5169 redriver registered`；
  I2C 0x28 / GPIO58 / QUP1(qupv3_id_1 + gpi_dma1) 均正确；typec port0 与内置屏无影响。
- 方案 A 快速验证（probe 强制 USB+DP 直通）后插 DP 显示器：`card0-DP-1` 仍 disconnected。
- 关键证据：
  - passive 转接器：`port0-partner/accessory_mode=none`、`supports_usb_power_delivery=no`；
  - 换 PD 线后：`supports_usb_power_delivery=yes`，但 `accessory_mode` 仍 none、无任何 altmode 注册，
    partner 在 sysfs 反复重枚举；
  - DP PHY 持续 `phy-88e8000.phy.1 poweron -110` + `msm_dp_display_host_phy_init failed -110`。
- 结论：DP 卡在 **ADSP/PD 的 DisplayPort altmode 协商层**（未上报 0xff01）；PS5169 与线材都不是卡点，
  `-110` 是下游现象。
- 驱动最终态：probe 置 SAFE，按 typec_mux/typec_switch 收到的 altmode 状态切换（不强制直通）。
- 后续若继续 DP：需从 ADSP PD 固件/配置或 pmic-glink altmode 消息侧排查，mainline 可调空间有限。

## 电源键与休眠唤醒（2026-12-02）

- 现象：熄屏/待机后按电源键无法唤醒。
- 根因：yudi DTS 未 `#include "pmk8350.dtsi"`，且 SoC dtsi 中 `&pon_pwrkey` 默认
  `status = "disabled"`，导致 PMIC 电源键驱动 `pm8941-pwrkey` 从未 probe
  （无 Power Button 输入设备、无唤醒源）。
- 修复：
  - `#include "pmk8350.dtsi"`（默认 SID 0，与 vendor `spmi/qcom,pmk8350@0` 一致）；
  - `&pon_pwrkey { status = "okay"; }`。驱动自带 `device_init_wakeup(...,1)` 与
    `enable_irq_wake`，无需额外 `wakeup-source`。
- 验证（v80）：
  - `input: pmic_pwrkey` 注册成功；`/sys/kernel/debug/wakeup_sources` 含 pwrkey；
  - `systemctl suspend` 后按电源键可唤醒：dmesg 见
    `PM: suspend entry (s2idle/deep)` → `PM: suspend exit`；
  - **s2idle 与 deep 两种模式实测都能正常恢复**。
- 说明：默认 `mem_sleep` 仍为 `deep`；如需更保守可 `echo s2idle > /sys/power/mem_sleep`。

## Type-C 键鼠 / 外接屏（2026-12-04，v96 镜像，待实测）

### 改动

1. `&usb_1_dwc3` 从 `peripheral` 改为 OTG 双角色：
   `dr_mode = "otg"`、`usb-role-switch`、`role-switch-default-mode = "host"`，
   PHY 为 `<&usb_1_hsphy>, <&usb_1_qmpphy QMP_USB43DP_USB3_PHY>`；
   `&usb_1` 去掉只适用于 USB2-only 的 `qcom,select-utmi-as-pipe-clk`。
   数据角色来自 ADSP 上的 PD（pmic-glink/UCSI）：UCSI 对不认识的外设会报
   `USB_ROLE_NONE`，dwc3 落到默认 host，Type-C 键鼠/扩展坞才能用（与 liuqin 一致）。
2. `&usb_1_qmpphy` 显式设置
   `compatible = "qcom,sm8475-qmp-usb3-dp-phy", "qcom,sm8450-qmp-usb3-dp-phy"`。
   sm8450 兼容项在驱动里映射到 **sm8350** 的 serdes/PLL 参数，与 sm8475 PHY
   不匹配，这是之前 `DP PHY initialization failed: -110` 的疑似根因。
3. PS5169 注册为 `typec_retimer`，连接器用 `retimer-switch = <&ps5169>` 引用；
   pmic-glink altmode 在 DP/USB 状态切换时会同时驱动 fsa4480（mux）与 PS5169
   （retimer，配置 DP/USB 通道、AUX 与 HPD）。
4. initramfs：提前 `modprobe ps5169`；并在等待 UDC 的循环里**持续**把
   `/sys/class/usb_role/*/role` 写回 `device`，保证接电脑时 gadget 网络
   （ACM + RNDIS，`192.168.42.2`）仍是可靠的救援通道。

### 与充电 / 调试的关系

- 充电：PD 供电协商在 ADSP，`power-role = "dual"` 未改；OTG host 只影响数据角色，
  不影响插充电器或 PD 扩展坞取电。
- 调试：接电脑时 PD 报 data role=device，dwc3 回到 device，gadget 正常；
  若 PD 报 `NONE`，开机阶段由 initramfs 强制 device 兜底。运行中如角色被切成
  host 导致 gadget 消失，可 SSH 或本地执行：

  ```sh
  echo device | sudo tee /sys/class/usb_role/*/role
  ```

### 待实测确认

- 插 USB-C 键鼠：`lsusb` 能看到设备，`/sys/class/typec/port0/data_role` 为 `host`。
- 插外接屏：dmesg 出现 pmic_glink altmode 的 DP 通知，`card0-DP-1` 变 connected，
  `DP PHY initialization failed` 不再出现。
- 接电脑：`192.168.42.2` 的 SSH 与 `/dev/ttyACM0` 仍可用。
- 插充电器：`/sys/class/power_supply/*/status` 正常充电。

回滚：`fastboot flash boot_a output/boot/boot_a-backup-before-v95.img`（或上一版可用镜像）。
