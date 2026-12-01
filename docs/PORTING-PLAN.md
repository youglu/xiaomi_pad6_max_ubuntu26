# yudi 移植计划（Phase 1 结论 → Phase 2 行动）

## 0. 现状

| 资产 | 状态 |
|---|---|
| 真机硬件采集 | 完成（`docs/HARDWARE-INVENTORY.md`） |
| 参考项目 liuqin | 已克隆 `xiaomipad-6pro-mainline`（含固件、配置、安装脚本、硬件支持表） |
| liuqin 主线内核 | 已获取 DTS/绑定头（`linux-sm8450-liuqin/arch/arm64/boot/dts/qcom`，Linux 6.17） |
| yudi 官方 dtbo | 已解包并反编译，第 40 项即 yudi（含面板完整初始化序列） |
| yudi 主线骨架 | **已存在** `sm8475-xiaomi-yudi.dts`（约 960 行），覆盖平台基础 + 显示 + 触摸 + UFS + PCIe + BT |
| yudi 厂商内核仓库 | 已克隆（仅 GKI 内核，不含 vendor DTS；固件/配置可参考） |

## 1. Phase 2 第一批：修正骨架 DTS（基于已核实事实，不猜测）

必须修正/补全项（每项都有运行时证据）：

1. `i2c5` 增加 `fsa4480@42`（当前只有 ktz8866b 与 eusb2 repeater）。
2. `i2c9` 打开并加入 `ps5169@28`（`mi,ps5169`，enable GPIO58）、`ntag5@54`、`nq@28`（可选，先 disabled）。
3. 新增 `i2c13`：`nanosic@4c`（键盘 MCU）。
4. `i2c15` / `i2c17`：各 4× `cs35l43@40..43`（先只写节点，`status` 可暂缓）与 `wcd938x` codec、`sound` 卡。
5. 增加 `pmic-glink`（UCSI / altmode）与 battery/charger（`qcom_battmgr`）。
6. 增加 `pmr735b` PMIC 及 regulator。
7. hall 按键：`lid_hall` GPIO10、`table_hall` GPIO23。
8. USB：恢复 USB3 PHY（厂商 DT `usb-phy = <ssphy hsphy>`），保留 eusb2 repeater 覆盖参数。
9. DP Alt Mode：补 `sde_dp_aux` 与 `mdss_dp0` 连接。
10. 未支持外设（sensors/指纹/NFC/IR/相机）显式 `status = "disabled"` 并加注释，避免误导。

验收：`dtc` 编译无 error；`make dtbs_check`（尽可能）；关键属性与 `yudi-hardware/device-tree` 运行时值逐项比对一致。

## 2. Phase 3 顺序（风险优先）

| 顺序 | 内容 | 依赖 | 备注 |
|---|---|---|---|
| 1 | 串口 console + 基础启动（UFS、ramoops、pmic） | 骨架现有内容 | `serial0 = &uart7` 已在骨架 |
| 2 | 显示最小可用：单 DSI + DSC + 背光 | panel 驱动 | 先用 dtbo 中现成 on/off 序列 |
| 3 | 双 DSI 同步 + 120Hz | 上一步 | 骨架已有 dual-dsi 属性 |
| 4 | 触摸（含坐标映射、旋转 270°） | 显示可用 | 固件 m80 |
| 5 | USB2（骨架现状） → USB3 + PS5169 | 供电表核实 | 厂商 DT 有 `ps5169` |
| 6 | Wi-Fi/BT（ath11k/WCN6855） | 固件 | liuqin 同芯片已验证 |
| 7 | 音频：WCD938x → 2 颗 CS35L43 → 8 颗 | AudioReach | 最大工作量 |
| 8 | 电量/充电/DP Alt Mode | pmic-glink | |
| 9 | 键盘/霍尔/手写笔 | nanosic/hall | |
| 10 | 传感器/指纹/NFC/IR/相机 | 无主线驱动 | 可选或后置 |

## 3. 需要用户决策/外部条件

1. **内核编译环境**：当前仅有 Windows。内核与 DTB 构建需要 Linux 环境（WSL2 或独立构建机/容器）。
   建议在 Phase 3 前搭建 WSL2 Ubuntu 24.04/26.04 构建环境（或确认你有构建服务器）。
2. **GitHub 直连不稳定**：git 协议当前被重置，已改用 codeload/raw 下载；后续拉取驱动源码时可能需要代理/镜像。
3. **yudi 厂商内核仓库**：`yudi-t-oss` 仅含 GKI 内核，不含 vendor DTS 与 vendor 驱动；
   因此本项目的板级事实以「真机 DT + 官方 dtbo + 主线」为准（已满足要求）。
4. **启动验证方式**：`fastboot boot` 能力未验证，Phase 5 前需只读探测（不写分区）。

## 4. 明确不做的事

- 不把 liuqin 的面板时序、校准数据、MAC/序列号写入 yudi。
- 不使用未经证据支持的 GPIO/寄存器/初始化序列。
- 不执行任何 `fastboot flash/erase/format`、不改分区表与 slot。
