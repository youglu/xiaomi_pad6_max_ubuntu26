# liuqin vs yudi 硬件差异矩阵

对比对象：

- **liuqin**：Xiaomi Pad 6 Pro（SM8475），参考项目 `xiaomipad-6pro-mainline` + `linux-sm8450-liuqin`（6.17 主线，
  `arch/arm64/boot/dts/qcom/sm8475-xiaomi-liuqin.dts`）
- **yudi**：Xiaomi Pad 6 Max 14（SM8475），真机采集见 `docs/HARDWARE-INVENTORY.md`，
  官方 dtbo 第 40 项 `yudi-hardware/dtb/dtbo/dtbo-40-id0-rev0.dts`，主线已有骨架
  `linux-sm8450-liuqin/arch/arm64/boot/dts/qcom/sm8475-xiaomi-yudi.dts`

分类：`FULL` 直接复用 / `PARTIAL` 需改动 / `NEW` 需新适配 / `UNKNOWN` 证据不足

## 总矩阵

| Hardware | liuqin | yudi | Reuse | Action |
|---|---|---|---|---|
| SoC | SM8475 | SM8475 | FULL | 直接用 `sm8475.dtsi` + `sm8450-*` 平台节点 |
| CPU | 1×X2 + 3×A710 + 4×A510 | 同 | FULL | 平台级，无板级差异 |
| GPU | Adreno 730 | Adreno 730（`Adreno730v3`） | FULL | 仅改 `zap-shader` 固件路径 `qcom/sm8475/yudi/a730_zap.mbn` |
| Memory | 8/12GB | 8GB | FULL | 无需改动 |
| Storage | UFS（SM8475 UFS HC） | Samsung KLUEG8UHGC-B0E1 256GB，`1d84000.ufshc` | FULL | UFS HC/PHY 供电沿用，reset gpio 210 已在骨架中 |
| Display ctrl | SDE + 双 DSI + DSC | SDE + 双 DSI + DSC | FULL | `ae00000.qcom,mdss_mdp` 同平台 |
| Panel | NT36532，2880×1800，120Hz，双 DSI，DSC，CSOT/TM 双供应商 | **m80_42_02_0a**，2880×1800，120Hz，双 DSI，DSC，CSOT | PARTIAL | 复用 `panel-novatek-nt36532.c`，替换为 m80 时序/DSC/初始化序列（dtbo 第 40 项完整可得） |
| Backlight | KTZ8866（单颗？骨架仅 1 个） | **KTZ8866 + KTZ8866B 双颗**（i2c1/i2c5 各 0x11） | PARTIAL | 增加第二颗背光节点；`backlight-b@11` 已在骨架中 |
| Touch | NT36532（SPI，`novatek,NVT-ts-spi`） | NT36532（SPI0，IRQ GPIO21） | FULL | 骨架已就绪；仅固件换 `novatek_nt36532_m80_fw_csot.bin` |
| Stylus | 支持（wgp） | 支持（`novatek,wgp-stylus`） | FULL | 同驱动 |
| Audio codec | WCD9380（无 MBHC） | WCD938x（rx/tx macro + slave） | PARTIAL | 复用 wcd938x 驱动，需确认 yudi AMIC 走线与 mic 数量（8 扬声器系统麦克风阵列） |
| Speaker amps | **4× CS35L41**（i2c15 两颗 + i2c17 两颗） | **8× CS35L43**（i2c15 四颗 0x40-43 + i2c17 四颗 0x40-43） | PARTIAL | 同总线布局，数量翻倍，芯片型号不同（CS35L43 需确认上游 `cs35l41` 驱动是否兼容其 chip id/DSP 固件） |
| Audio 框架 | AudioReach + 4 功放 sound card | 同上 + 8 功放 | PARTIAL | sound card 的 DAI link 扩展到 8 个 amp |
| Wi-Fi | QCA6490 / WCN6855（PCIe + ath11k） | QCA6490（PCIe `1c00000.qcom,pcie`） | FULL | 骨架已含 `pci17cb,1103` 与 wcn6855-pmu 供电 |
| Bluetooth | WCN6855（`qcom,wcn6855-bt`，UART20） | QCA6490（UART20） | FULL | 骨架已就绪，`max-speed = 3200000` |
| USB | DWC3 + QMP（USB3+DP AltMode）+ FSA4480 | DWC3 + QMP 双 PHY + **PS5169** + **EUSB2 repeater @0x4f** + FSA4480 | PARTIAL | 骨架当前为 **USB2-only**（`qcom,select-utmi-as-pipe-clk`）。2026-12-01 实测：直接改为 OTG+role-switch+USB3 PHY 会导致**启动黑屏且 USB 不枚举**，已回退；DP 需另行以可观测方式推进。运行时证据：`usb-phy = <&usb_2_ssphy &usb_2_hsphy>`、ps5169 en=GPIO58 |
| Type-C | UCSI / pmic-glink | UCSI / pmic-glink（`port0`） | FULL | 复用 pmic-glink |
| DisplayPort | DP Alt Mode（usb_1_qmpphy） | DP Alt Mode（`card0-DP-1`, `sde_dp_aux`） | PARTIAL | 2026-12-01：DTS 启用后 `card0-DP-1` 已枚举（disconnected），插显示器后 HPD 到达控制器但 `DP PHY init -110`。根因：altmode 未协商出 DisplayPort（`supported_accessory_modes` 仅 `analog_audio debug`，partner 无 SVID）；vendor 的 `ucsi_glink` 依赖 **PS5169**，主线无该驱动，DP altmode 前置信道缺失 |
| PMIC | pm8350/8350b/8350c/8450/pmk8350/pmr735a | 同上 + **PMR735B** | PARTIAL | 追加 `pmr735b.dtsi` 与 regulator 节点 |
| Battery / 充电 | pmic-glink battmgr | 10000mAh，双电量计 fg1/fg2，PD/PPS | PARTIAL | 复用 battmgr；双电量计是否需双实例待确认 |
| Haptics | 有 | `qcom,hv-haptics` + pm8350b swr haptics | FULL | 平台节点 |
| Sensors | 加速计等（SSC） | BMI3x0 + AK0991x + TCS3701（全走 Qualcomm SSC） | **NEW/UNKNOWN** | 主线无 SSC；需改走直连 I2C 驱动或暂不支持 |
| Fingerprint | FPC（SPI10） | **Goodix**（reset GPIO41 / irq GPIO40，`uinput-goodix`） | NEW | 需 Goodix 驱动 + libfprint，非内核主线 |
| Keyboard | Nanosic WN8030 @ i2c13 0x4c | Nanosic 803 @ i2c13 0x4c（`nanosic,803`） | PARTIAL | 复用 `hid-nanosic`；compatible/固件差异需确认 |
| Hall | 2 个 hall（lid/tablet） | 2 个 hall（lid GPIO10 / table GPIO23） | FULL | 骨架复用 liuqin 写法，GPIO 换为 10/23 |
| NFC | 无 | **NTAG5 @ i2c9 0x54** + `qcom,sn-nci` @0x28 | NEW | 主线无 ntag5 驱动，可先 status=disabled |
| IR | 无 | `ir-spi@0`（spi13） | NEW | 可选，后置 |
| Camera | S5KJN1 后摄 | 3 个 DT 槽位（型号未知） | UNKNOWN | 主线 CAMSS 对 SM8475 支持不完整，建议后置 |

## 关键结论

1. **平台层（CPU/GPU/UFS/PCIe/PMIC 框架/DRM 框架/UCSI）几乎零差异**，liuqin 已完成的 SM8475 主线适配可直接复用。
2. **显示/触摸是同族方案**（Novatek NT36532 + 双 DSI DSC + KTZ8866），只需替换面板时序与固件，这是最大的复用红利。
3. **音频是主要工作量**：功放从 4×CS35L41 变 8×CS35L43，芯片型号变化需要驱动层确认。
4. **yudi 多出的外设**（NFC、IR、PS5169、双 KTZ8866、Goodix 指纹、三颗传感器）均可先 disable，不影响桌面可用。
5. 主线仓库已存在 `sm8475-xiaomi-yudi.dts` 骨架，但存在明确缺口（见 `docs/PORTING-PLAN.md` 第 1 节）。

## 已核实的 I2C / SPI 映射（运行时 DT + 主线 dtsi 对照）

| 主线标签 | 控制器地址 | yudi 实际设备（运行时 DT） | 厂商总线号 | 骨架现状 |
|---|---|---|---|---|
| `i2c1` | `@984000` | `ktz8866@11`（背光 A） | vendor i2c-6 | 已写 |
| `i2c5` | `@994000` | `ktz8866@11`(B)、`fsa4480@42`、`eusb2_repeater@4f` | vendor i2c-0 | 缺 `fsa4480@42` |
| `i2c9` | `@a84000` | `ps5169@28`、`ntag5@54`、`nq@28`(SN-NCI) | vendor i2c-1 | 被注释 |
| `i2c13` | `@a94000` | `nanosic@4c`（键盘 MCU） | vendor i2c-7 | 缺失 |
| `i2c15` | `@880000` | 4× `cs35l43@40..43` | vendor i2c-2 | 被注释 |
| `i2c17` | `@888000` | 4× `cs35l43@40..43` | vendor i2c-5 | 被注释 |
| `spi4` | `@990000` | `novatek@0` + `xiaomi_touch@0` | vendor spi0 | 已写 |
| `spi13` | `@a94000` | `ir-spi@0` | vendor spi13 | 被注释 |
| — | `sde_dp_aux` | DP AUX | vendor i2c-8 | 缺失 |

> 映射依据：`yudi-hardware/device-tree/aliases/i2c*`（vendor 编号→控制器地址）与
> `sm8450.dtsi` 中 `i2cN: i2c@...` 标签，逐一对应。
