# 驱动映射（yudi）

基线：`linux-sm8450-liuqin`（Linux 6.17，liuqin 已验证主线树）
板级文件：`arch/arm64/boot/dts/qcom/sm8475-xiaomi-yudi.dts`（仓库内已有骨架，需补全）

## 1. 子系统 → 驱动映射

| 子系统 | 目标驱动（主线/liuqin 树内） | 状态 | 说明 |
|---|---|---|---|
| CPU DVFS | `qcom-cpufreq-hw` | 复用 | 平台级 |
| GPU | `msm`（a6xx）+ freedreno/Mesa | 复用 | `zap-shader` 固件路径换 yudi |
| UFS | `ufs-qcom` + `qcom-qmp-ufs-phy` | 复用 | 需确认 `qmp-v4-cape` PHY 表在主线覆盖 |
| DRM | `msm`（DPU/DSI/DSC/双 DSI） | 复用 | 平台级 |
| Panel | `panel-novatek-nt36532.c`（liuqin 树内驱动） | PARTIAL | 换成 m80 时序 + DSC + 初始化序列 |
| 背光 | `ktz8866`（liuqin 树内驱动，`kinetic,ktz8866a/b`） | PARTIAL | 需同时驱动两颗 |
| 触摸 | `novatek-nvt-ts`（SPI，`novatek,NVT-ts-spi`） | 复用 | 换 m80 固件 |
| 音频 Codec | `wcd938x` + `wcd938x-sdw`（wcd9380/9385） | 复用 | 需核对 AMIC 走线 |
| 音频平台 | `lpassaudiocc`/`lpass-cdc`/`q6apm`(AudioReach) | 复用 | liuqin 已跑通 |
| 功放 | `cs35l41`（SoundWire/I2C） | PARTIAL | CS35L43 芯片 ID / DSP 固件需验证；数量 8 |
| Wi-Fi | `ath11k`（PCIe，WCN6855/QCA6490） | 复用 | 需要 yudi 的 board-2.bin/固件 |
| Bluetooth | `hci_qca` + `qcom,wcn6855-bt` | 复用 | UART20 |
| USB | `dwc3-qcom` + `qcom-qmp-combo` + `ucsi`(pmic-glink) | PARTIAL | 骨架当前 USB2-only，需恢复 USB3 |
| Type-C/PD | `pmic-glink`（`qcom_pmic_glink`, ucsi, altmode） | 复用 | |
| 充电/电量 | `qcom_battmgr`（pmic-glink） + `pm8350b` | PARTIAL | 双电量计待确认 |
| Haptics | `qcom-hv-haptics` / `pm8xxx-vibrator` | 复用 | |
| 键盘 | `hid-nanosic`（`nanosic,wn8030` / `nanosic,803`） | PARTIAL | compatible 增加 `nanosic,803` |
| Hall | `gpio-keys` + hall 事件 | 复用 | GPIO 10 / 23 |
| 指纹 | 无主线驱动（Goodix） | NEW | 需自写或用户态方案，可后置 |
| 传感器 | 无 SSC 主线支持 | NEW/UNKNOWN | BMI3x0/AK0991x/TCS3701 均无主线驱动 |
| NFC | 无 NTAG5 主线驱动 | NEW | 可 disabled |
| 红外 | `ir-spi` | NEW | 可 disabled |
| 相机 | `camss`（SM8475 支持不完整） | UNKNOWN | 后置 |
| PMIC | `pm8350/pm8350b/pm8350c/pm8450/pmk8350/pmr735a/pmr735b` | PARTIAL | yudi 多一颗 PMR735B |

## 2. 需要在 yudi DTS 中补齐的节点（对照骨架）

| 编号 | 缺口 | 依据 |
|---|---|---|
| G1 | `i2c5` 缺 `fsa4480@42`（USB-C 模拟音频/DP 切换） | 运行时 i2c@994000 |
| G2 | `i2c9`（ps5169@28、ntag5@54、nq@28）整体被注释 | 运行时 i2c@a84000 |
| G3 | `i2c13` nanosic 键盘（0x4c）缺失 | 运行时 i2c@a94000 |
| G4 | `i2c15`/`i2c17` 共 8× `cs35l43` + audio sound card 缺失 | 运行时 i2c@880000/888000 |
| G5 | `wcd938x` codec 与 `sound` 节点、麦克风映射缺失 | 厂商 DT 与 liuqin 对照 |
| G6 | `pmic-glink`（UCSI/altmode）+ battery/charger 缺失 | 厂商 DT、liuqin 有 |
| G7 | USB3 PHY 被移除（当前 high-speed 单 PHY） | 厂商 DT `usb-phy = <ssphy hsphy>` |
| G8 | `pmr735b` PMIC 与 regulator 缺失 | `ro.boot`/runtime DT 存在 pmr735b |
| G9 | hall 按键（GPIO10/23）缺失 | 厂商 DT `xiaomi_hall` |
| G10 | `sde_dp_aux` / DP Alt Mode 输出缺失 | 运行时 `card0-DP-1` |
| G11 | sensors/指纹/NFC/IR 未处理（建议显式 `status = "disabled"` 记录） | 采集结果 |

## 3. 固件清单（需随内核一同提供）

| 用途 | 期望路径 | 来源 |
|---|---|---|
| GPU zap | `qcom/sm8475/yudi/a730_zap.mbn` | 骨架已写，需从原厂 `a730_zap.*` 重命名/转换 |
| ADSP/CDSP/SLPI | `qcom/sm8475/yudi/{adsp,cdsp,slpi}.mbn` | 骨架已写 |
| 触摸 | `qcom/sm8475/yudi/novatek_nt36532_m80_fw_csot.bin` | 骨架已写；原厂在 `/vendor/firmware` |
| Wi-Fi | `ath11k/WCN6855/hw2.x/board-2.bin`、`amss.bin`、`m3.bin` | liuqin 项目 `device/firmware` 已有同芯片 |
| BT | `qca/hpbtfw21.tlv` 等 + nvm | 同上 |
| 功放 DSP | `cs35l43-dsp*.wmfw` 等 | 原厂固件分区 |

## 4. 与 liuqin 驱动差异对比（代码级需确认项）

1. `panel-novatek-nt36532.c`：liuqin 面板 `xiaomi,pipa-nt36532`（m81），yudi 为 m80；
   需新增 compatible、m80 时序表、DSC 参数、上电/复位时序（GPIO0 reset、dvdd buck GPIO2、dvdd ldo GPIO93、iovdd pm8350c_l2）。
2. `cs35l41`：liuqin 用 CS35L41（4 颗）；yudi 是 CS35L43（8 颗）。需确认芯片 ID 兼容与 `cirrus,cs35l43` compatible。
3. `hid-nanosic`：yudi compatible 为 `nanosic,803`，liuqin 为 `nanosic,wn8030`。
4. `ktz8866`：yudi 有两颗（`ktz8866a`/`ktz8866b`），需确认 liuqin 驱动支持双实例与不同 sinks 配置。
5. `ath11k`：需确认 QCA6490 的 `hw2.1` 固件集与 board 文件可用（liuqin 已验证同芯片）。
