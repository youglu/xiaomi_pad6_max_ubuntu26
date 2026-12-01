# yudi（Pad 6 Max 14）Ubuntu 26.04 移植可行性评估

> 依据：`docs/HARDWARE-INVENTORY.md` 及真机采集数据。凡是无法用现有证据确认的上游支持情况，一律标注“待核实”，不作为结论。

## 一、总体结论

**技术可行，但必须“分阶段可运行”推进，不能一次到位。**

有利条件（全部有实证）：

1. 平台与参考设备同族：SM8475（cape），与 liuqin（SM8450/waipio 族）共享绝大多数平台驱动与 DTS 骨架，复用面大。
2. 面板初始化序列完整可得：官方 dtbo 第 40 项包含 `m80_42_02_0a` 的完整 `dsi-on/off-command`、DSC 参数、时序、电源与背光 GPIO，**不需要猜测**。
3. 触摸、背光、音频功放、USB 切换等外设的 I2C/SPI 地址、GPIO、compatible 全部已从运行时设备树与 `/sys` 确认。
4. 原厂镜像包完整（`/run/media/youg/diskE1/roms/yudi/yudi_images_mui14.tgz`，含
   boot / vendor_boot / dtbo / vbmeta / super），具备恢复能力；bootloader 已解锁且
   Magisk 可 root，便于抓日志。
   ⚠️ 注意：`../partition_backup_full/` 的 **A 槽 boot/vendor_boot/dtbo 备份实测为全零**
   （备份时分区正被挂载），不可作为回滚依据；回滚请用上述原厂包。
   详见 `docs/DTS-PORTING.md` 的「安全告警」一节。
5. GPU 为 Adreno 730，属于 Mesa/freedreno 成熟代际，硬件加速不构成阻塞。

不利条件（真实风险）：

1. 显示是**双 DSI + DSC 的 LCD 面板**，且为小米私有面板，必须自写 panel 驱动；这是最大工作量。
2. 触摸为 **Novatek SPI**（`NVT-ts-spi`），与上游常见的 I2C 触摸驱动不同路。
3. 8× CS35L43 功放 + WCD938x + LPASS 组合，音频链路完整复现难度最高。
4. 传感器（TCS3701、AK0991x）、指纹（Goodix）、相机（高通 CAMSS）在上游支持有限或缺失。
5. 厂商内核为 5.10 GKI，DT 属性大量为 vendor 私有（`mi,*`、`qcom,mdss-*` 扩展），不能直接搬进 mainline。

## 二、子系统可行性矩阵

| 子系统 | 关键硬件 | 证据 | 上游支持判断 | 难度 | 结论 |
|---|---|---|---|---|---|
| CPU/调频 | 4×A510 / 3×A710 / 1×X2 | `28-cpufreq.txt` | SM8450 族 cpufreq-hw 已有；SM8475 需核实 OPP 表 | 低 | 可复用 |
| GPU | Adreno 730 | D06 | freedreno/msm 属成熟代际 | 低-中 | 可复用 |
| 内存/UFS | Samsung KLUEG8UHGC-B0E1，qmp-v4-cape PHY | D08 | qcom UFS 驱动成熟；**cape 专用 PHY 表需核实** | 中 | 可复用（需验证） |
| 显示控制器 | SDE `ae00000.qcom,mdss_mdp` | D04 | msm DRM 支持 SM8450 族，DSC/双 DSI 有先例 | 中 | 可复用 |
| 面板 | m80_42_02_0a（2880×1800@120，双 DSI+DSC，LCD） | D14/D11/D01 | **上游无该面板驱动** | **高** | 必须新写 |
| 背光 | KTZ8866 ×2（i2c 0x11） | D05 | 上游无 ktz8866 驱动（需核实） | 中 | 需新驱动（可先 PWM 兜底） |
| 触摸 | Novatek NVT-ts-spi，SPI0 CS0，IRQ GPIO21 | D05/D03 | 上游 novatek-nvt-ts 为 I2C；SPI 变体需改/新写 | 中-高 | 部分新增 |
| USB | dwc3 a600000，UCSI/PMIC-Glink，ps5169/eusb2/fsa4480 | D01/D05 | dwc3+qcom glue 成熟；UCSI glink 已有；redriver 驱动需核实 | 中 | 基本复用 |
| 电源/充电 | PM8350B + pmic_glink + qti_battery_charger，双电量计 | D07 | 上游 qcom_battmgr 支持 PM8350B | 中 | 可复用（需验证） |
| 音频 | WCD938x + 8×CS35L43 + LPASS CDC/SWR | D05/D09 | WCD938x、lpass macro 已有；**cs35l43 上游支持需核实**（同族 cs35l41 有驱动） | **高** | 部分复用+新增 |
| Wi-Fi | QCA6490 over PCIe，cnss2 | D08/D09 | ath11k 对该芯片支持需核实（固件/board-2.bin 依赖） | 中-高 | 待核实 |
| 蓝牙 | QCA6490 组合（btqca） | D09 | 需要 nvm/rampatch 与 UART/SLIM 配置 | 中 | 待核实 |
| 传感器 | BMI3x0 / AK0991x / TCS3701 | `21-sensors.txt` | BMI3xx 类有上游 IIO 驱动（需核型号）；AK0991x、TCS3701 无 | 中 | 部分新增 |
| 相机 | cam-sensor0/1/2（型号未知） | D14 | SM8450 CAMSS 上游支持不完整 | **很高** | 建议后置/暂缓 |
| 指纹 | Goodix | D14/D03 | 无内核驱动，需 libfprint 用户态方案 | 高 | 可选，暂缓 |
| 键盘/霍尔 | Xiaomi Keyboard + xiaomi-hall | D03/D14 | 需自写 hall/键盘输入驱动（简单） | 低-中 | 可后置 |
| NFC/红外 | NTAG5、ir-spi | D05/D14 | 实物是否装配待确认 | 低 | 可选 |

## 三、关键技术路线

1. **内核基线**：严格沿用 liuqin 项目已验证的 mainline 版本，不自行升级；yudi 以独立分支/独立 DTS 加入，不改动参考项目源。
2. **DTS 来源三合一**：
   - 上游 `sm8450`/`sm8475`（cape）平台 DTS（SoC 级）；
   - 运行时合并设备树 `yudi-hardware/device-tree/`（确认最终生效值）；
   - 官方 dtbo-40 反编译 DTS（板级私有属性、面板/触摸/功放/GPIO）。
   - 只把 mainline 认识的属性写进 mainline DTS；`mi,*`、`qcom,mdss-*` 私有属性改写成 mainline 等价描述或落到驱动里。
3. **面板驱动**：新建 `panel-xiaomi-m80` 之类的 DRM panel 驱动，直接使用 dtbo 中现成的 on/off 序列与 DSC 参数；先点亮 60Hz DSC 单链路验证，再上双 DSI 120Hz。
4. **触摸驱动**：以 mainline novatek 驱动为基底增加 SPI 传输层（复用现有 NVT 协议与坐标/手势逻辑），先保证单点+多点+坐标映射，手写笔后置。
5. **音频**：先 WCD938x（耳机/USB-C）通路，再逐个 CS35L43 加入（8 颗可先只启用 2 颗验证链路），最后做 8 扬声器与 DSP 固件（`cs35l43-dsp*.wmfw` 已在固件分区）。
6. **启动测试**：优先确认 bootloader 是否支持 `fastboot boot`（**尚未验证**，禁止假设）；若不支持，任何写入 boot 分区的操作都必须走审批流程。

## 四、分阶段落地计划（对应项目 Phase 2-5）

| 阶段 | 目标 | 退出标准 |
|---|---|---|
| P2 | yudi DTS 骨架：SoC/CPU/GPU/UFS/USB/PMIC + 串口日志 | dtc 编译通过、dt-schema 尽量通过、与运行时 DT 关键属性一致 |
| P3-a | 显示最小可用：单 DSI + DSC + 背光 + 简单 framebuffer/DRM | 屏幕出图，分辨率正确 |
| P3-b | 触摸可用 + USB OTG + UFS 挂载 | 可操作、可挂载 rootfs |
| P4 | Ubuntu 26.04 rootfs + systemd + GDM/GNOME（软件渲染兜底） | 进桌面 |
| P4+ | GPU 硬件加速、120Hz、自动旋转 | GNOME 合成走 GPU、刷新率可切 |
| P5 | Wi-Fi/BT/音频/电量/充电/传感器逐项点亮 | 按功能测试表逐项签收 |

## 五、必须由用户确认/批准的事项

1. **是否克隆参考仓库**（xiaomipad-6pro-mainline、MiCode yudi-t-oss/liuqin-t-oss 内核源码）用于 Phase 1 的差异矩阵：需要较大网络下载与磁盘空间。
2. **是否允许 `fastboot boot` 试探**（先只读查询 bootloader 能力，再决定是否加载临时镜像）。
3. 任何 `fastboot flash/erase`、写 boot/vendor_boot/vbmeta/super、改 slot 的操作：**默认禁止**，逐次审批。

## 六、当前证据缺口（会直接影响 DTS 准确性）

1. `/sys/kernel/debug/gpio` 未采集（debugfs 未挂载）——需要每个 GPIO 的实际方向/电平用于核对 pinctrl。
2. `dtb_idx=2` 与 dtbo 组合的加载顺序未确认。
3. 相机模组型号、CSI lane 映射未知。
4. `ps5169/eusb2/fsa4480` 的具体 GPIO 与 I2C 时序仅知地址，未核对 mainline 绑定名字。
5. `fastboot boot` 能力未知。

> 结论：显示与触摸是决定“能不能跑起来”的两个闸门，均已具备完整硬件证据（面板序列、触摸总线/中断），因此**判定为可行**；音频、相机、指纹、传感器属于“可延后、可降级”的功能项，不阻塞桌面可用。
