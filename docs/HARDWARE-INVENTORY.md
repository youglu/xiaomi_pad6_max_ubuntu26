# yudi 硬件清单（基于真机 ADB 采集）

- 设备：Xiaomi Pad 6 Max 14（codename `yudi`，型号 2307BRPDCC）
- 采集时间：2026-11-26，Magisk Root 已授权（`u:r:magisk:s0`）
- 采集方式：ADB（shell + root），并解包官方 MIUI14 工厂镜像（dtbo / vendor_boot / boot）
- 所有条目均标注证据来源；无证据项统一标记 `UNKNOWN`

## 证据索引

| 编号 | 来源 |
|---|---|
| D01 | `yudi-hardware/device-dump/root/yudi_dump/01-cmdline-bootconfig.txt`（/proc/cmdline、/proc/bootconfig） |
| D02 | `.../02-partitions.txt`、`03-by-name.txt` |
| D03 | `.../04-input.txt`（/proc/bus/input/devices、getevent -pl） |
| D04 | `.../05-display.txt`（/sys/class/drm、backlight） |
| D05 | `.../06-i2c-spi.txt`（i2c/spi/spmi/slimbus 设备与 of_node compatible） |
| D06 | `.../07-gpu.txt`（kgsl） |
| D07 | `.../08-power.txt`（power_supply uevent、qcom-battery） |
| D08 | `.../09-storage-net.txt`（UFS 型号、net 设备与 PCI 路径） |
| D09 | `.../10-firmware-modules.txt`（/vendor/firmware、modules.load） |
| D10 | `.../11-kernel-config.txt`（/proc/config.gz 全量） |
| D11 | `.../13-dmesg.txt`（内核日志） |
| D12 | `yudi-hardware/device-dump/0*.txt`（无 root 阶段 dumpsys/props 等） |
| D13 | `yudi-hardware/device-tree`（运行时合并后完整设备树） |
| D14 | `yudi-hardware/dtb/dtbo/dtbo-40-id0-rev0.dts`（官方 dtbo 第 40 项 = yudi 覆盖层） |
| D15 | `yudi-hardware/dtb/vendor_boot/vendor_boot_image.dts`（cape 平台基础 DTB） |
| D16 | `yudi-hardware/dtb/extract-log.txt`（DTB 提取记录） |

> `androidboot.dtbo_idx = 40`、`androidboot.dtb_idx = 2`（D01），dtbo 第 40 项 model 为
> `"Yudi based on Qualcomm Technologies, Inc SM8475"`（D14），可确认板级覆盖层对应关系。

## 1. 设备与系统

| 项 | 值 | 证据 |
|---|---|---|
| 产品名 / codename | yudi | `ro.product.device`（D12） |
| 型号 | 2307BRPDCC | `ro.product.model`（D12） |
| Android / MIUI | 13 / V14.0.6.0.TMHCNXM | `ro.build.fingerprint`（D12） |
| Build ID | TKQ1.221114.001（2023-09-15） | D12 |
| Bootloader | 已解锁（verifiedbootstate=orange, flash.locked=0） | D12 / D01 |
| HW 版本 | hwversion 11.9.0，region CN，hwlevel MP | D01 |
| Slot | `_a` | D01 |
| 内核 | 5.10.160-android12-9-00009-g473de68c2a4e（GKI vendor kernel，clang 12.0.5） | `03-kernel.txt` |
| 启动方式 | bootconfig（`/proc/cmdline` 无传统 bootargs 段） | D01 |

## 2. SoC / CPU / GPU

| 项 | 值 | 证据 |
|---|---|---|
| SoC | SM8475（platform `taro`，QCOM 代号 cape） | `ro.soc.model`、D15 |
| CPU | 8 核：4×Cortex-A510 + 3×Cortex-A710 + 1×Cortex-X2 | `04-cpuinfo`、`28-cpufreq` |
| A510 频率 | 300MHz – 2016MHz | 同上 |
| A710 频率 | 633.6MHz – 2745.6MHz | 同上 |
| X2 频率 | 787.2MHz – 3187.2MHz（scaling_available 上限 2995.2MHz） | 同上 |
| GPU | Adreno 730（kgsl 报告 `Adreno730v3`），node `3d00000.qcom,kgsl-3d0` | D06 |
| GPU 频率 | 220 / 285 / 324 / 364 / 439 / 515 / 580 / 645 / 710 / 765 / 815 / 862 / 900 MHz | D06 |
| GPU 固件 | `a730_zap.*`、`a730_sqe.fw` | D09 |
| 显示控制器 | `ae00000.qcom,mdss_mdp`（SDE，crtc0-4） | D04 |

## 3. 内存与存储

| 项 | 值 | 证据 |
|---|---|---|
| 内存 | 8GB（MemTotal 7,742,616 kB），LPDDR5X | `06-meminfo.txt` |
| zram swap | 6GB（现网配置） | `06-meminfo.txt` |
| 存储 | Samsung `KLUEG8UHGC-B0E1` UFS 256GB | D08 |
| /data 容量 | 222G（f2fs） | `df -h` |
| UFS 控制器 | `1d84000.ufshc`，PHY `qcom,ufs-phy-qmp-v4-cape` | D01 / D05 |
| 分区布局 | A/B 双槽 + 动态分区（super），完整清单见 D02 | D02 |

## 4. 显示（重点）

| 项 | 值 | 证据 |
|---|---|---|
| 面板选择 | **`qcom,mdss_dsi_m80_42_02_0a_dsc_video`** | D01 `msm_drm.dsi_display0=...` |
| 面板类型 | LCD（同 dtbo 内 OLED 面板均显式 `physical-type="oled"`，m80 无此属性），双 DSI + DSC | D14 |
| 物理尺寸 | 301.5mm × 188.4mm（≈14.0 英寸） | D14 `mdss-pan-physical-*-dimension` |
| 分辨率 | 2880×1800（DRM hactive=2880, vactive=1800） | D04 / D11 |
| 刷新率 | 120 / 90 / 60 / 50 / 48 / 30 Hz（DSI 报 `2880x1800x{120,90,60,50,48,30}vid`） | D04 |
| 时序（120Hz） | hbp=76 hsw=20 hfp=130 vbp=118 vsw=2 vfp=26，clk=830,950,000 Hz | D11 |
| 时序（50Hz） | hbp=76 hsw=20 hfp=518 vbp=118 vsw=2 vfp=1582，clk=830,950,000 Hz | D11 |
| DSC | 8bpc/8bpp，slice 720×20，2 slice/pkt，DSC v1.1 | D14 |
| 面板初始化序列 | 完整 `qcom,mdss-dsi-on-command` / `off-command` 已在 D14（fragment@105） | D14 |
| 背光 | KTZ8866（i2c-0@0x11 `ktz8866b`、i2c-6@0x11 `ktz8866`），`panel0-backlight`，12-bit（max 4095） | D05 / D04 |
| 显示电源 | vddd/vsn/vsp/dvdd_ldo/dvdd_buck GPIO 稳压 + PM8350C PWM | D14 |
| 色彩/HDR | colorMode 0/7/9（sRGB/P3），HDR10/HLG/Dolby，峰值 600nits，min 2nits | `12-dumpsys-display.txt` |
| 外部显示 | DisplayPort alt-mode 可用（`card0-DP-1`，`sde_dp_aux` = i2c-8） | D04 / D05 |
| 旋转 | panel 原生纵向，`primary_display_orientation=ORIENTATION_270` | `ro.surface_flinger.*` |

## 5. 触摸 / 手写笔

| 项 | 值 | 证据 |
|---|---|---|
| 触摸 IC | Novatek `novatek,NVT-ts-spi`，SPI0 CS0（`spi0.0`），IRQ GPIO 21 | D05 / D14 |
| 输入节点 | `NVTCapacitiveTouchScreen` + `xiaomi-touch` | D03 |
| 驱动模块 | `nt36532_touch.ko` + `xiaomi_touch.ko` | D09 / lsmod |
| 手写笔 | dtbo 中 `novatek,pen-support`，pen 频率档命令（30/48/50/60/90/120Hz） | D14 |
| 触控压感辅助 IC | `nanosic,803` @ i2c-7 0x4c（4 个 GPIO：irq/reset/status/sleep） | D05 / D14 |

## 6. 音频

| 项 | 值 | 证据 |
|---|---|---|
| Codec | WCD938x（rx/tx macro + slave） | D14 / D05 |
| 平台音频 | LPASS CDC（rx/tx/va/wsa/wsa2 macro）、SWR、`spf_core`/`gpr` | D09 |
| 扬声器功放 | **8× CS35L43**：i2c-2 @0x40-0x43 与 i2c-5 @0x40-0x43 各 4 颗 | D05 / D11 |
| 其他功放 | WSA883x ×2（对应 macro 在 yudi 中 `status="disabled"`） | D14 |
| ALSA 声卡 | `waipio-mtp-snd-card`（card0） | `15-audio.txt` |
| 耳机/USB-C 音频 | `fsa4480-i2c` @ i2c-0 0x42（模拟开关）；`snd-usb-audio-qmi` 模块存在 | D05 / D09 |

## 7. Wi-Fi / Bluetooth

| 项 | 值 | 证据 |
|---|---|---|
| Wi-Fi 芯片 | QCA6490（`qca_cld3_qca6490.ko`、`cnss2`） | D09 / D11 |
| 总线 | PCIe `1c00000.qcom,pcie` → `0000:01:00.0` | D08 |
| 接口 | `wlan0`（当前 802.11ax / 5GHz 2401Mbps 实测） | D12 |
| 固件 | `/vendor/firmware/wlan/*`、`BTFM.bin` | D09 |
| Bluetooth | QCA6490 组合方案（`btpower.ko`、`bt_fm_slim.ko`、`hci` 走 `qca` 驱动） | D09 / D14 |

## 8. USB / Type-C / 充电

| 项 | 值 | 证据 |
|---|---|---|
| USB 控制器 | `a600000.dwc3`（`androidboot.usbcontroller`） | D01 |
| Type-C | `port0`（ucsi_glink，`qcom,pmic_glink` ucsi1） | D05 / `16-usb.txt` |
| 数据切换 | `mi,ps5169`（i2c-1 0x28） | D05 |
| 信号重定时 | `nxp,eusb2-repeater`（i2c-0 0x4f） | D05 |
| 音频切换 | `qcom,fsa4480-i2c`（i2c-0 0x42） | D05 |
| 无线充电 | `power_supply/wireless` 存在 | `20-battery.txt` |

## 9. 电源 / 电池

| 项 | 值 | 证据 |
|---|---|---|
| 电池 | `M80_10000mah`，10,000mAh，Li-poly，双电芯双电量计（fg1/fg2） | D07 |
| 满充容量设计值 | 10,000,000 µAh；当前 FULL 7,930,000 µAh；循环 384 次 | D07 |
| 充电协议 | USB-PD / PD_PPS / DCP / CDP / ACA，BrickID | D07 |
| PMIC | PM8350 / PM8350B / PM8350C / PM8450 / PMK8350 / PMR735A / PMR735B（SPMI） | D05 / D14 |
| 管理框架 | `pmic_glink` + `qti_battery_charger_main`，UCSI | D09 |
| 触觉 | `qcom,hv-haptics` + `pm8350b-swr-haptics` | D03 / D14 |

## 10. 传感器

| 传感器 | 型号 | 证据 |
|---|---|---|
| 加速度计 / 陀螺仪 | Bosch BMI3x0（accel 0x0b、gyro 0x29） | `21-sensors.txt` |
| 磁力计 | AKM AK0991x（0x15） | 同上 |
| 环境光 | AMS TCS3701（0x33/0x34，含 wakeup 变体） | 同上 |
| 方向/姿态 | Xiaomi/QTI 合成（orientation、device_orient、pickup、screen_down） | 同上 |
| 计步 | XiaoMi V2.14 step detector/counter | 同上 |
| 框架 | Qualcomm SSC（`sensors_ssc.ko`） | D09 |

## 11. 相机

| 项 | 值 | 证据 |
|---|---|---|
| DT 传感器槽位 | `qcom,cam-sensor0/1/2` + `eeprom0/1/2` + `actuator0`（均 `status="ok"`） | D14 |
| 配置标记 | `androidboot.camera.config = "n"` | D01 |
| 实物模组型号 | `UNKNOWN`（需 vendor 相机库或实拍确认） | — |

## 12. 其他外设

| 项 | 值 | 证据 |
|---|---|---|
| 指纹 | Goodix（`goodix,fingerprint`、`xiaomifp.ko`，输入节点 `uinput-goodix`） | D14 / D03 |
| 霍尔 | `xiaomi-hall`：`lid_hall` + `table_hall`（键盘保护套/支架检测） | D14 / D03 |
| 磁吸键盘 | `Xiaomi Keyboard` / `Xiaomi Mouse` 输入设备（pogo pin） | D03 |
| NFC | NXP NTAG5（i2c-1 @0x54）+ `qcom,sn-nci`；DT 中已 enable，需实物确认是否装配 | D05 / D14 |
| 红外 | `ir-spi@0`（status ok） | D14 |
| 背光/面板 ID | KTZ8866 `panelid-gpio` | D14 |
| 安全 | QSEECom、smcinvoke、KeyMint、TEE | D09 |

## 13. 待确认（UNKNOWN）

1. 相机实物模组型号与 CSI PHY lane 映射（仅知 3 个 DT 槽位）。
2. NFC / 红外是否为该型号实装（DT enable，但需要 `hardwareinfo` 或实物验证）。
3. `dtb_idx=2` 对应的具体 DTB 条目编号与 dtbo 组合加载顺序（需 bootloader 日志）。
4. 电池是否确为双电芯并联（fg1/fg2 同时存在，倾向双电芯）。
5. Wi-Fi 6GHz（6E）能力（芯片支持，需 `iw phy` 验证）。
6. 触摸 SPI 频率、上电时序（DT 中有 pinctrl/regulator，未逐项确认）。
7. `fastboot boot` 是否被该 Bootloader 允许（决定 Phase 5 非破坏性启动方案）。

## 14. 已生成产物

| 路径 | 内容 |
|---|---|
| `yudi-hardware/device-dump/` | 无 root 阶段采集（props、dumpsys、cpuinfo 等） |
| `yudi-hardware/device-dump/root/yudi_dump/` | root 阶段采集（cmdline、bootconfig、i2c、power、dmesg、config.gz 等） |
| `yudi-hardware/device-tree/` | 运行时合并后的完整设备树（26,922 个节点文件） |
| `yudi-hardware/dtb/dtbo/` | 官方 dtbo.img 全部 50 个 DTB 及反编译 DTS（含 yudi 第 40 项） |
| `yudi-hardware/dtb/vendor_boot/` | vendor_boot 内 DTB（cape 平台基础）与 cmdline |
| `yudi-hardware/boot-image/boot_cmdline.txt` | boot.img 头部 cmdline（空，实际参数来自 bootconfig） |
| `scripts/` | 采集与解析脚本（可重复执行） |
